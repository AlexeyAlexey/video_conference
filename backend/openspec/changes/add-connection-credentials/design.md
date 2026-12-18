# Design

## Context

The signaling portal issues join credentials server-side
(`SignalingServerAdminPortal.Applications.SharedLinkConnectionCredentials`
+ `SignalingServerAdminPortal.AuthToken`). The stream portal resolves
servers (`Applications.ConnectionInfo`) but leaves token minting to
callers: `Streaming.SharedLink`/`PhoneCall` fetch `connection-info` and
sign JWTs with the app-registered key pair
(`Streaming.AuthToken`, `kid = "application_id/key_id"`).

This change adds the portal-side credential endpoint. Reusable pieces
already in place: `Applications.authenticated_application/1` (`aak_`
only, enabled app), `Applications.stream_servers/2` (country pools),
`SigningKeys.first_enabled_signing_key/0` + `decrypt_signing_key/1`,
the `ApiKeyAuth` plug, and the four-piece JSON controller pattern.
Missing pieces: the stream portal has no `AuthToken` module, and its
`Application` schema has no `channel_name` — so the signaling
`shared_link_conference` channel check has no counterpart and drops
away.

## Goals / Non-Goals

**Goals:**

- `POST /api/application/connection-credentials` in the portal router's
  `[:api, ApiKeyAuth]` scope, per the spec delta.
- Per-entry join JWTs signed by the portal's signing keys
  (`kid` = signing key record id).
- Same deterministic server resolution as `connection-info`.

**Non-Goals:**

- Switching `Streaming.SharedLink`/`PhoneCall` (or `RestAPI`) to the
  new endpoint — separate change.
- Serving portal signing public keys to stream servers — out-of-band
  distribution, same as the signaling portal.
- Changing `connection-info` or any existing contract.
- Making `exp` a request parameter — it is a code constant (2 h) for now.

## Decisions

### New `StreamServerAdminPortal.AuthToken`, not `Streaming.AuthToken`

Mirror `SignalingServerAdminPortal.AuthToken` verbatim (Joken,
`generate_token(params, %SigningKey{}, pem)`, `kid` = `key.id`,
`verify_token/2` for tests). `Streaming.AuthToken` is not reusable: it
signs with a `%{application_id, key_id, private_key, algorithm}` map
and a composite `kid` aimed at the `GET /api/stream-server/public-key`
verification path — a different trust model.

### `Applications.ConnectionCredentials` builds on `ConnectionInfo`'s machinery

`execute(application_id:, keys:, participant_id:, exp:)` reuses the
convert → validate → resolve shape of `ConnectionInfo.execute/1`:
country pools come from `Applications.stream_servers/2` with the same
`"any"`-pool widening, rendezvous selection is the same
`key <> ":" <> server.id` hash, and unsatisfiable codes return
`{:error, :unprocessable_entity, codes}` for the whole request — no
partial results. The signing key is fetched once; each entry's token
carries `room_id` = `key` verbatim, `stream_type`, `participant_id`,
`application_id`, `host` = selected `server.host`, `exp`. Each entry
returns `%{key, country_code, stream_type, uri, cert_hash?, token}`
with `uri = "https://" <> host <> "?auth_token=" <> token`. Any signing
failure fails the whole request `:service_unavailable` (fail-closed,
as in signaling).

### `exp` computed in the controller

`exp: System.system_time(:second) + @default_token_ttl` with
`@default_token_ttl 7_200` — the same wiring as the signaling
controller (1 h there). The context signature stays `exp:` in unix
seconds, so promoting it to a request parameter later is a
controller-only change.

### `key` length cap lives on the context module

`@key_max_length 64` + `key_max_length/0` on
`Applications.ConnectionCredentials`, read by `*Validations`. The
signaling side hangs `shared_link_id_max_length/0` off its
`Application` schema, but the stream `Application` has no key concept —
the cap belongs to this endpoint's contract.

### Validation split (per the controller-pattern skill)

- `ConnectionCredentialsValidations.validate/1`: structural only —
  `participant_id` is an integer, `keys` is a list of 1–4, each entry
  a `{"key","country_code","stream_type"}` map of binaries.
- Context: value checks — `key` non-empty and ≤ 64 chars, country
  format, `stream_type in ["video","audio","any"]`
  → `{:error, :invalid_keys}`; `participant_id` →
  `{:error, :invalid_params}`. Both map to 400 in `*ErrorJSON`
  (mirroring `ConnectionInfoErrorJSON` plus an `:invalid_params`
  clause).

### Response echoes `stream_type`; `uri` embeds the token

Entries render `{key, country_code, stream_type, uri, cert_hash?,
token}` where `uri` is the connect-ready address
`url <> "?auth_token=" <> token` (i.e.
`"https://" <> host <> "?auth_token=" <> token`) — no `/stream_type`
path segment, per the requested format `"{uri}?auth_token={token}"`.
The bare `token` is returned alongside so callers can compose other
URI shapes themselves, and the `stream_type` echo makes entries
self-describing since clients send several per room.

### Naming: `ConnectionCredentials*`, not `SharedLink*`

The stream portal has no shared-link concept; `key` is an opaque room
identifier. Modules: `Applications.ConnectionCredentials`,
`Applications.connection_credentials/1`, and
`…Portal.Applications.ConnectionCredentials{Controller,JSON,
Validations,ErrorJSON}` at path `/connection-credentials`.

## Risks / Trade-offs

- Portal-signed tokens (`kid` = signing key id) need stream servers to
  trust the portal's signing public keys; no endpoint serves them →
  accepted, mirrors the signaling portal's out-of-band distribution;
  called out in proposal Impact.
- `key` is embedded verbatim in the JWT `room_id` — arbitrary caller
  content reaching the stream tier → capped at 64 chars (the topic
  constraint) and documented as not-for-secrets in the spec.
- Fixed 2 h TTL may outlive short sessions → deliberate for now; the
  context takes `exp` so a future param needs no context change.
- `stream_type: "any"` is a pass-through wildcard whose semantics are
  the verifier's → portal only validates the enum membership.
