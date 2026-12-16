# Design

## Context

The signaling server admin portal already owns every domain piece this
endpoint needs — applications with an immutable `channel_name`,
signaling servers (unique `host`, optional `country`, free-form
`settings`, m2m assignment), portal-global signing keys (`id` doubles
as JWT `kid`, `algorithm`, AES-encrypted `private_key`, `enabled` /
`deleted_at`) — plus a tested `ApiKeyAuth` plug that resolves `saak_` /
`sigak_` secrets to `conn.assigns.api_credential`. What it lacks is any
API route: the router only pipes `:browser`, and
`SignalingServerAdminPortal.Applications` has no
`authenticated_application/1`, no country-pool query, and no
credentials resolver.

The reference implementation is the stream portal's
`POST /api/application/connection-info`: `ApiKeyAuth` →
`authenticated_application` → `*Validations` → context `execute` →
country-grouped pools → rendezvous (HRW) select → `*JSON` /
`*ErrorJSON`. `TelephoneSwitchboard.AuthToken.generate_token/2` shows
the Joken pattern for minting JWTs from a decrypted DB key
(`Joken.Signer.create(alg, %{"pem" => pem}, %{"kid" => kid})`).

## Goals / Non-Goals

**Goals:**

- First `[:api, ApiKeyAuth]` scope in the signaling portal router,
  exposing `POST /api/application/shared-link-connection-credentials`.
- `saak_`-only authorization, channel-gated to
  `shared_link_conference`, deterministic server resolution, and JWT
  minting from a portal signing key — all mirroring existing patterns.
- Disabled-application `saak_` credentials rejected at the plug (401),
  matching stream portal semantics.

**Non-Goals:**

- The `sigak_` endpoint that will serve signing public keys to
  signaling servers for JWT verification (separate change).
- Rewiring the backend's own shared-link flow
  (`Signaling.SharedLink.ConnectionCredentials`, env-based) to consume
  this endpoint.
- `exp` as a request parameter — the caller default suffices for now.

## Decisions

### Route and module layout mirror the stream portal

`scope "/api/application",
VideoConferenceWeb.SignalingServerAdminPortal.Applications` piped
through `[:api, ApiKeyAuth]`, with
`SharedLinkConnectionCredentialsController` + `SharedLinkConnectionCredentialsJSON` +
`SharedLinkConnectionCredentialsValidations` + `SharedLinkConnectionCredentialsErrorJSON`.
Alternative — a flat `Applications` namespace-less controller —
rejected: cross-portal symmetry makes the API predictable and the
JSON-api-controller-pattern skill already names the stream files as
the reference.

### `Applications.shared_link_connection_credentials/1` delegates to an `execute` module

New `SignalingServerAdminPortal.Applications.SharedLinkConnectionCredentials`
mirrors `ConnectionInfo`: `execute(application_id:, country_code:,
shared_link_id:, participant_id:, exp:)` → normalize/validate → fetch
pool → rendezvous select → build `{uri, topic, token}`. Facade on
`Applications` keeps call-site symmetry
(`Applications.shared_link_connection_credentials(...)`).

`exp` is a required kwarg (unix seconds). The controller computes
`exp = System.system_time(:second) + 3600` behind a
`@default_token_ttl` attribute — the request carries no exp param, but
keeping it an explicit input leaves the door open to a per-request or
per-application TTL later.

### Pool query mirrors `stream_servers/1`

New `Applications.signaling_servers(application_id:, country_codes:)`
joins `SignalingServer` through `SignalingServerApplication`, filters
`country in ^codes` (skipped for `[]`/`nil`), and groups by `country`.
`"any"` widens the fetch to the whole assigned pool exactly like
`ConnectionInfo`'s `put_any_pool/2`.

### Rendezvous key is `channel_name/application_id/shared_link_id`

`"shared_link_conference/<app_id>/<link_id>"` hashed with each server
id; `Enum.max_by(pool, sha256(key <> ":" <> server.id))` — identical to
the stream selector. The channel prefix keeps the scheme honest when
other channels gain the endpoint; `application_id` scopes selection
per app; `shared_link_id` is what pins every participant of a
conference to one server — using `participant_id` would scatter them.

### URI scheme comes from application config, default `wss`

`uri = scheme <> "://" <> server.host <> "/socket"` where `scheme` is
read from `Application.get_env(:video_conference,
:signaling_server_admin_portal)[:socket_scheme]`. The config is wired
in `runtime.exs` as `socket_scheme:
System.get_env("SIGNALING_SERVER_SOCKET_SCHEME") || "wss"`; only `ws`
and `wss` are honored, anything else resolves `wss`. One scheme per
deployment fits how the portal operates — signaling servers behind the
same TLS posture — and keeps a `ws` dev override one env var away (the
env-based flow already runs `ws://127.0.0.1:4001/socket`). Alternative —
`server.settings["scheme"]` — rejected: it made every server's URI
depend on unvalidated per-row input and scattered a deployment-level
choice across rows.

### Signing key selection and JWT minting

`SigningKeys.first_enabled_signing_key/0`:
`where: is_nil(deleted_at) and enabled, order_by: [asc: inserted_at],
limit: 1` — "first" mirrors `self_signing_parameters` ordering. The
private half is decrypted via `KeyEncryption.decrypt/1`; any failure
(absent key, `nil` ciphertext, decrypt error) collapses to
`{:error, :service_unavailable}` → 503.

A new `SignalingServerAdminPortal.AuthToken` (parallel to
`TelephoneSwitchboard.AuthToken`) signs with
`Joken.Signer.create(key.algorithm, %{"pem" => pem}, %{"kid" => key.id})`.
Claims are built explicitly — `topic_prefix`, `topic_postfix`,
`shared_link_id`, `participant_id`, `application_id`, `host`, `exp` —
and passed to `encode_and_sign`, so
the caller-supplied `exp` is authoritative rather than Joken's
generated default. `kid` carries only the key `id` (no
`application_id/` prefix — portal keys are global).

### Auth plug gains the application-enabled lookup

`Applications.get_api_key_by_prefix(prefix, :application_enabled)` is
added verbatim from the stream portal, and `ApiKeyAuth` switches the
`"saak"` branch to it — a disabled application's credential then fails
with the plug's uniform 401, identical to an unknown prefix. The
endpoint-level `authenticated_application/1` (new, mirroring the
stream portal's) still resolves the `{:application, key}` tuple and
re-checks `enabled`, mapping any non-`saak` credential to
`{:error, :unauthorized}` → 401.

### Error contract

| Condition | Term | Status |
|---|---|---|
| `sigak_` or unauthenticated credential | `:unauthorized` | 401 |
| Disabled/missing application at endpoint | `:not_found` | 404 |
| Malformed params (`country_code`, `shared_link_id` 1..64, `participant_id` int) | `:bad_request` / `:invalid_params` | 400 |
| `channel_name != "shared_link_conference"` | `:unsupported_channel` | 422 |
| No assigned server for `country_code` | `{:unprocessable_entity, code}` | 422 (detail names the code) |
| No usable signing key | `:service_unavailable` | 503 |

Response on success: `{"uri", "topic", "token", "country_code"}` —
`country_code` echoes the normalized request code (`"any"` stays
`"any"`, matching the stream API's echo semantics).

### README

A "Signaling server admin portal" section gains a JSON API table row
for the endpoint and a note that `shared_link_id` is embedded verbatim
in `topic` and JWT claims — visible to signaling servers — so it must
not carry sensitive information.

## Risks / Trade-offs

- **A configured `socket_scheme` could be garbage** → the resolver
  whitelists `ws`/`wss` and defaults to `wss`, so a misconfigured
  `SIGNALING_SERVER_SOCKET_SCHEME` can't leak into `uri`.
- **Participants hitting different servers** → mitigated by hashing
  `shared_link_id` (never `participant_id`); a spec scenario asserts
  same-link/different-participant convergence.
- **Signing key rotation mid-flight** → `kid` in the JWT header pins
  verification to the issuing key; a rotated-out key breaks joins only
  for tokens minted after removal — acceptable, standard JWT trade-off.
- **Plug behavior change for `saak_`** → only this endpoint consumes
  `saak_` today; aligning with the stream portal now prevents two
  divergent disabled-app semantics.
