# Design

## Context

`Streaming.SharedLink.ConnectionCredentials` resolves servers via the
remote `connection-info` endpoint (`Streaming.ConnectionInfo` →
`RestAPI.connection_info`) and mints join JWTs locally through
`Streaming.ConnectionCredentials` with the self app's published
signing key. The remote equivalent already exists:
`POST /stream-server-admin/api/application/connection-credentials`
returns `%{key, country_code, stream_type, uri, cert_hash?, token}`
per requested `{key, country_code, stream_type}` entry — signed by the
portal's signing key. The signaling side sets the precedent this
design mirrors end to end:
`Signaling.SharedLink.ConnectionCredentials` — `self_credential` →
`RestAPI` call → adapt → error mapping. See proposal.md — Why.

## Goals / Non-Goals

**Goals:**

- One new `RestAPI` client function on the existing
  `StreamService.RestAPI` — no new module.
- `Streaming.SharedLink.ConnectionCredentials` becomes a thin
  credential-resolve → remote-call → adapt pipeline, keeping the
  `switchboard_<type>_uri` / `switchboard_<type>_server_cert_hash`
  envelope the caller and JSON view consume.
- Token `room_id` stays byte-identical to today
  (`conference/<type>/<link_id>`) by construction.
- Dead local-minting code removed in the same change.

**Non-Goals:**

- No changes to the remote endpoint, its controller, or the
  `application-stream-connection-credentials` capability.
- No `kid` trust path on the stream server — portal-signed tokens
  (`kid` = bare signing-key record id) cannot be verified by the
  stream server today; that is a separate cross-repo change. Until it
  lands these credentials authenticate nothing new — accepted, same
  staging posture as when the endpoint shipped.
- No `phone_call` migration — its tokens need `custom_params` claims
  (`from`/`to`/`direction`/`called_at`) the endpoint's fixed claim set
  cannot express. `Streaming.ConnectionInfo`, `Streaming.AuthToken`,
  `self_signing_parameters`, and the `phone_call` clause stay.
- No `event` stream credentials — the endpoint's `stream_type` enum
  (`video`/`audio`/`any`) has no `event`, and we deliberately do not
  widen the enum or substitute `"any"` (a token claiming `"any"`
  breaks the server's literal `"event"` matching).

## Decisions

### `RestAPI.connection_credentials/3` on the existing client

```elixir
connection_credentials(host, api_key, %{keys: keys, participant_id: pid})
```

POSTs `"#{@base_path}/connection-credentials"` with the params map
verbatim — `keys` entries are `%{key, country_code, stream_type}`.
Same response mapping (`{:ok, body}` on 2xx, `{:error, status, body}`
otherwise, `{:error, exception}` on transport) and same
`:stream_service_rest_api` env-merge test hook as `connection_info/3`.
Alternative considered: a dedicated client module — rejected;
`connection-info` and `connection-credentials` are sibling endpoints
of the same `aak_`-authenticated API.

### Key carries the room claim verbatim

`key` = `"conference/<stream_type>/<link_id>"` — the endpoint embeds
it verbatim as the JWT `room_id`, so the claim keeps exactly the
format local minting produced. `stream_type` rides as its own field.
A 22-char `link_id` keeps `key` ≤ 39 chars, under the endpoint's
64-char cap. Alternative considered: keep the old
`"<link_id>/<type>"` connection-info key — rejected; `room_id` would
change shape and every participant would land in a differently-named
room than before.

### Response adaptation keys off `stream_type`, not `key`

Entries are matched to `switchboard_<stream_type>_*` output fields via
the echoed `stream_type` (the endpoint returns entries in request
order and echoes both `key` and `stream_type`). A requested type whose
entry is missing or carries no usable `uri`/`token` → log +
`:service_unavailable`, the same fail-closed posture as a malformed
`connection-info` entry today. The `uri` field is used verbatim — it
is already connect-ready; `cert_hash` maps straight through (`null`
when absent), and `token` is not propagated (the URI embeds it).

### `event` dropped at the call site

`SharedLinkPublicController` hardcodes `stream_types:
["audio", "video"]` in both actions; `SharedLinkPublicJSON` keeps its
field mapping so `stream_server_event_*` render `null` — zero public
JSON changes, and the frontend never reads those fields (only a
comment mentions them). Alternative considered: sending
`stream_type: "any"` for the event entry — rejected; the token's
`stream_type` claim would be `"any"` and the stream server matches
`"event"` literally.

### Error mapping mirrors the signaling module

- `{:error, 422, body}` → `{:error, remote_error_detail(body)}` — the
  fallback controller renders binary errors as 422.
- `self_credential` errors and every other remote/transport failure
  (including remote 400/401/503) → `{:error, :service_unavailable}`
  with an error log (503 surface).
- `{:ok, body}` where a requested type's entry is missing or carries
  no binary `uri` → log + `:service_unavailable`.

### Test seam mirrors `stub_connection_info`

`StreamServiceFixtures` gains `stub_connection_credentials` modeled on
`SignalingServicesFixtures.stub_shared_link_credentials`: a `plug:`
stubbing the remote response and reporting `{:remote_request, detail}`
so tests can assert method, path, `x-api-key`, and body (including
`participant_id` and the `keys` entries).

### Dead code removal

`Streaming.ConnectionCredentials` loses its only `"conference"`
caller → the conference clause and the fallback error clause
(`stream_type not in @stream_type`) are deleted along with their
tests. The `phone_call` clause survives unchanged, so the module and
`Streaming.AuthToken` live on.

## Risks / Trade-offs

- **Portal-signed tokens verify nowhere yet** → the stream server's
  `kid` resolution expects `<app_id>/<key_id>`; a bare record-id `kid`
  is rejected before signature checks. Deployment ordering: this can
  ship before the trust path exists — every issued credential is
  well-formed, verification just isn't wired; the stream-server side
  is a separate change.
- **Server selection input changes** (`key` becomes
  `conference/<type>/<link_id>` instead of `<link_id>/<type>`) →
  rendezvous hashing may pin a link's types to different servers than
  before the deploy. Both are deterministic within a pool snapshot —
  no correctness issue, only a re-pinned mapping.
- **Lost `custom_params` claims** (`connection_type`, `stream_type`) →
  the stream server reads `custom_params` only for phone-call routing
  and binds `_custom_params` in the conference path — safe to drop.
- **Latency unchanged** — still one remote call per credentials
  request; `retry: false` kept, matching `connection_info`.
