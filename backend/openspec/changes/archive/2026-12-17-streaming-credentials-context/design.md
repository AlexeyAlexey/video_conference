# Design

## Context

`TelephoneSwitchboard.SharedLinks.ConnectionCredentials` and
`TelephoneSwitchboard.PhoneCalls` each carry the same four-step stream
pipeline — `StreamService.self_credential/0`,
`StreamService.self_signing_parameters/0`,
`StreamService.RestAPI.connection_info/3`, and a `build_credentials`
reduce over `ConnectionCredentials.for/1` + `AuthToken`. The signaling
context (`lib/video_conference/signaling/`) shows the target shape: a
`<domain>` facade module plus `<domain>/connection_credentials.ex`
owning the credential pipeline end to end, with the switchboard calling
it as one step. See proposal.md — Why.

## Goals / Non-Goals

**Goals:**

- `lib/video_conference/streaming/` mirrors `lib/video_conference/
  signaling/`: `Streaming.SharedLink` and `Streaming.PhoneCall` facades,
  each delegating to a sibling `ConnectionCredentials.execute/1`.
- The four-step remote pipeline is written once, in
  `Streaming.ConnectionInfo`, and reused by both credential modules.
- `ConnectionCredentials.for/1` and `AuthToken` move to the `Streaming`
  namespace — they mint the JWTs the stream server verifies, which is
  streaming's core operation.
- Callers and the response envelope are untouched: same
  `TelephoneSwitchboard` facade signatures, same JSON keys, same error
  surfaces (`{:error, detail}` for remote 422s,
  `{:error, :service_unavailable}` otherwise).

**Non-Goals:**

- No changes to `AdminPortal.StreamService` or `RestAPI` — `Streaming`
  consumes them as-is.
- No changes to `Signaling.*` — the merge of `signaling_server_opts`
  stays in the switchboard orchestrator.
- No behavior, contract, or spec changes (skip_specs).
- No new remote endpoints or remote-call consolidation — the
  credentials flow still issues `connection-info` plus (for shared
  links) `shared-link-connection-credentials`.

## Decisions

### `Streaming.ConnectionInfo` owns the shared remote pipeline

```elixir
def execute(keys) :: {:ok, entries, signing_parameters} | {:error, term()}
```

One call wraps `self_credential` → `self_signing_parameters` →
`RestAPI.connection_info(host, secret, keys)`, preserving today's error
mapping (422 → remote detail; everything else → logged
`:service_unavailable`). Each `*.ConnectionCredentials` module then only
builds its `keys` list and its `build_credentials` reduce — the parts
that genuinely differ.

Alternative considered: duplicating the helpers in both new modules
(mirroring today's copy-paste) — rejected; that relocates the wart
instead of removing it. Alternative: a generic
`build_credentials(entries, key_prefix, opts_fun)` shared too —
rejected; the two `for` clauses take different params and the explicit
per-caller reduce matches the codebase's plain `with`-pipeline style.

### Facades take scalars, not schemas

`Streaming.PhoneCall.connection_credentials/1` receives
`phone_call_id`, `called_at` (unix ms, as the token claim needs),
`country_code`, `from_host_id`, `from`, `to_host_id`, `to`, `direction`,
`stream_types` — not a `%PhoneCall{}`. Same for `Streaming.SharedLink`:
`link_id`, `country_code`, `stream_types`, `participant_id` — not a
`%SharedLink{}`. `TelephoneSwitchboard` calls `Streaming`, so accepting
switchboard schemas would make `Streaming` depend back on
`TelephoneSwitchboard`. The caller converts (`PhoneCall.country/1`,
`unix_milli/1`, `link_country/1`) — one line each.

### `participant_id` minting stays in the switchboard orchestrator

The same minted id feeds both `Streaming.SharedLink` and
`Signaling.SharedLink`, so it is minted where both calls are visible —
in `SharedLinks.ConnectionCredentials` — and passed in, exactly how
`Signaling.SharedLink` already takes `participant_id:`.

### Moved modules keep their code verbatim

`TelephoneSwitchboard.ConnectionCredentials.for/1` →
`Streaming.ConnectionCredentials` and `AuthToken` → `Streaming.AuthToken`
are renames only (module names, `@moduledoc` touch-ups, alias updates).
Both `for` clauses move together — `Streaming.ConnectionCredentials`
becomes the single home for every stream-credential shape, and
`PhoneCalls` uses it via the new namespace either way.

### Orchestrators keep their domain steps

`SharedLinks.ConnectionCredentials.execute/1` keeps `one_by`, password
checks, `link_country`, `participant_id` minting, and the
`Map.merge`/`participant_id` envelope assembly — all of which are the
`conference-credentials` API contract, not streaming mechanics.
`PhoneCalls.connection_credentials/1` keeps `check_if_not_call_himself`
and `fetch_or_create_call`. Public signatures of `SharedLinks`,
`PhoneCalls`, and `TelephoneSwitchboard` do not change.

## Risks / Trade-offs

- **Facets of one call span three contexts** (`Streaming`,
  `Signaling`, `TelephoneSwitchboard`) → already true today via
  `Signaling.SharedLink`; this change makes the stream side symmetric
  rather than adding a new hop.
- **Namespace churn in tests/helpers** → mechanical: test files move
  with their modules and `AuthTokenTestHelper` is renamed to
  `Streaming.AuthTokenTestHelper`.
- **`Streaming.PhoneCall` decouples from `PhoneCall` schema changes**
  → intended: a schema field rename now fails compile at the
  switchboard call site, not inside the streaming pipeline.
