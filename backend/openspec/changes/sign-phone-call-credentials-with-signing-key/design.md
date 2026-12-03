# Design

## Context

`PhoneCalls.connection_credentials/1` creates or finds a `PhoneCall`,
then calls `ConnectionCredentials.for(connection_type: "phone_call",
..., host: "local")` per stream type. Tokens come from
`AuthToken.generate_token/1` — a fixed `Joken.Signer.create("RS256",
%{"pem" => config_private_key})` — and URIs/cert hashes come from the
`:stream_server` env config. The conference path already resolves both
server and signer through the portal: `StreamService.self_credential/0`
→ `RestAPI.connection_info/3` → `ConnectionCredentials.for/1` with
`uri:`/`cert_hash:`/`signing_parameters:` →
`AuthToken.generate_token/2` (`kid` = `application_id/key_id`, `alg`
from the key). This change replays that pattern on the phone-call
path; see proposal.md for motivation.

## Goals / Non-Goals

**Goals:**

- Phone-call tokens carry `kid` and are signed by the self app's first
  enabled published signing key, using the key's `algorithm`.
- Stream server URI/cert hash come from `connection-info`, keyed by
  `phone_call_id` so both directions land on the same servers.
- `phone_calls.country` (`null: false`, application default `"us"`)
  feeds `country_code`.
- The config-key signer and all four env vars are retired.

**Non-Goals:**

- Remote-host calls (`from_host_id`/`to_host_id` other than `"local"`)
  — the `connection_credentials` head stays `"local"`-only.
- Real country resolution (per-phone settings, number parsing) — the
  value is always `"us"` for now.
- Enforcing one-enabled-signing-key-per-app or key rotation.
- Removing the `phone_call` token's `host` claim or restructuring
  `custom_params` — claims are unchanged.

## Decisions

### Rebuild `phone_calls` to add `country` without a DB default

SQLite rejects `ADD COLUMN ... NOT NULL` without a default even on
empty tables, so the migration rebuilds: create `phone_calls_new` with
`country :string, null: false`, `INSERT ... SELECT ..., 'us' FROM
phone_calls`, drop, rename, recreate the `called_at` index. The
application-level default lives on the schema —
`field :country, :string, default: "us"` plus a `cast` in the
changeset — so `call_to/1` may accept a `country` attr, but no caller
passes one today. `phone_call_participants` references the call by
plain integer columns (no real FK), so it needs no rebuild.

Alternative considered: `default: "us"` on the column — rejected per
requirement; the DB must not silently fill the value, the application
owns the default. Alternative: drop + recreate (rows are ephemeral) —
rejected, rebuild-with-copy is no harder and survives a deployment on
a non-empty table.

### Resolve credentials in `PhoneCalls`, mirroring the shared-link flow

`connection_credentials/1` performs, after `check_if_not_call_himself`
and `fetch_or_create_call`: `self_credential()` →
`self_signing_parameters()` → `connection_info(host, secret, keys)`
with `keys = [%{key: "#{phone_call.id}/#{type}", country_code:
phone_call.country}]` → `build_credentials`. These are the same
private helpers `SharedLinks.ConnectionCredentials` already has —
`connection_info` with its 422/error mapping included.

Alternative considered: extracting the helpers into a shared module —
rejected for this change; the duplication is ~60 lines and a shared
home for the two flows can come later if a third consumer appears.
Alternative: resolving before creating the call — impossible, the key
needs `phone_call_id`. Consequence: a resolution failure leaves a
dangling call row; accepted (same exposure as today's flow, rows are
ephemeral).

### `ConnectionCredentials.for` phone_call clause takes the resolved inputs

New required kwargs on the `phone_call` clause: `uri:`, `cert_hash:`,
`signing_parameters:` — same shape as the conference clause. Claims
stay identical: `room_id`, `participant_id`, `host` (still the literal
`"local"` passed by the caller), `stream_type`, and `custom_params`
with `from_host_id`/`from`/`to_host_id`/`to`/`direction`/`called_at`/
`phone_call_id`. The env-config helpers (`uri/0`, `host/0`, `port/0`,
`stream_server_hash/0`) and the single-arg `switchboard_auth_token/1`
are deleted.

### Channel surface: catch-all error reply

`PhoneCalls.connection_credentials` returns
`{:error, :service_unavailable}` for self-credential, signing-params,
and resolution failures (422 keeps the remote detail as the error).
Both `PhoneChannel.handle_in` heads (`"call"`, `"income_call"`) gain a
final clause mapping any other error to
`{:reply, {:error, "service_unavailable"}, socket}` — today an
unmatched error raises `CaseClauseError` and kills the channel.

### Retire the config-key machinery wholesale

Once the `phone_call` clause is the last `generate_token/1` caller,
delete together: `generate_token/1`, `private_signer/0`,
`private_key/0`, `HostPublicKey` (a stub holding one hardcoded pubkey,
reachable only via `get_public_key_by_host/1` from the test helper),
`get_public_key_by_host/1`, and the host-string verification clause in
`AuthTokenTestHelper` — phone-call tests then verify against the
signing key's public half like conference tests do. The four env vars
and their config blocks leave `runtime.exs` (prod + dev blocks),
`dev.exs`, `test.exs`, `prod.exs`, and `.env.example`; the
`runtime.exs` `raise` for the missing private key goes with them.

## Risks / Trade-offs

- Resolution failure after `call_to` inserts → dangling
  `phone_calls`/participants row. Mitigation: none taken — rows are
  only meaningful inside the 30s pending window; cleanup can be added
  later without changing this design.
- Deployments still setting the four env vars break — the
  `TELEPHONE_SWITCHBOARD_PRIVET_KEY` `raise` in `runtime.exs` is
  removed, so a stale var is simply ignored, but an environment with
  no configured self app/signing key now fails calls with 503 instead
  of silently working off env config. Mitigation: backend-init tasks
  already seed a self app + signing key (`self_signing_parameters`
  resolution is part of the init verification).
- Signing key rotated mid-call → same semantics as conference: the
  next enabled key signs, already-issued tokens verify while the old
  remote public key lives.
- The stream server must verify `kid`-addressed phone-call tokens —
  same external contract as conference tokens; assumed already
  supported since `custom_params` claims are unchanged.
