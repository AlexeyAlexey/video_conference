# Proposal

## Why

Applications calling the stream server admin portal can resolve stream
servers (`connection-info`) but must mint participant join tokens
themselves with their own registered key pairs. The signaling portal
already issues server-signed join credentials for shared-link
conferences; the stream portal has no equivalent. Issuing credentials
in the portal centralizes signing-key custody and mirrors the proven
signing model.

## What Changes

- New endpoint
  `POST /stream-server-admin/api/application/connection-credentials`,
  reachable by `aak_` application credentials only.
- Request body: integer `participant_id` plus a `keys` list of 1–4
  `{"key", "country_code", "stream_type"}` entries. `key` is a
  non-empty string of at most 64 characters used verbatim as the JWT
  `room_id`; `country_code` is an ISO alpha-2 code or the `"any"`
  wildcard (case-insensitive); `stream_type` is one of `"video"`,
  `"audio"`, `"any"`.
- Response: a JSON array with one entry per requested `keys` element,
  in request order — `{key, country_code, stream_type, uri,
  cert_hash?, token}` where `uri` is the connect-ready address
  `"https://" <> host <> "?auth_token=" <> token` and `token` is the
  bare join JWT.
- One join JWT per entry, signed by the portal's first enabled,
  non-deleted signing key (`kid` = the key's record id). Claims:
  `participant_id`, `application_id`, `room_id` (the entry's `key`),
  `stream_type`, `host` (the selected server's host), and `exp` fixed
  in code to two hours from issue — not a request parameter.
- Server selection reuses the `connection-info` semantics: rendezvous
  (HRW) hashing per `key` over the application's assigned pool in the
  entry's country — or the whole assigned pool for `"any"`.
- Errors: 400 malformed body, 401 wrong credential type (or disabled
  application, rejected by `ApiKeyAuth`), 422 naming the unsatisfiable
  country codes, 503 when no usable signing key exists.
- New `StreamServerAdminPortal.AuthToken` module — the portal JWT
  signer mirrored from the signaling portal (`kid` = signing key
  record id), distinct from `Streaming.AuthToken` whose `kid` is
  `"application_id/key_id"`.
- New `Applications.ConnectionCredentials` context module plus an
  `Applications.connection_credentials/1` delegation, and the
  four-piece web layer (controller + JSON + Validations + ErrorJSON)
  per the project's JSON API controller pattern.

## Capabilities

### New Capabilities

- `application-stream-connection-credentials`: issues stream server
  connection credentials — the selected server's `url` and `cert_hash`,
  plus a signed join JWT — per requested `{key, country_code,
  stream_type}` entry to an authenticated `aak_` application over the
  stream server admin portal API.

### Modified Capabilities

- None. The `connection-info` contract is unchanged; this is an
  additive endpoint.

## Impact

- **Code**: new modules under
  `lib/video_conference/stream_server_admin_portal/` (`auth_token.ex`,
  `applications/connection_credentials.ex`) and
  `lib/video_conference_web/stream_server_admin_portal/controllers/`
  (`connection_credentials_{controller,json,validations,error_json}.ex`);
  one delegation added to `Applications`; one route added to the
  portal router's `/api/application` scope.
- **API**: new endpoint only; no existing contract changes.
- **Trust model**: issued JWTs are signed by portal-global signing
  keys (`kid` = signing key record id), not by application-registered
  public keys (`kid = application_id/key_id` used by
  `Streaming.AuthToken`). Stream servers verifying these tokens must
  trust the portal's signing public keys — distribution is
  out-of-band, as it is for the signaling portal.
- **Data/deps**: no migrations, no new dependencies (Joken is already
  used by the signaling portal's `AuthToken`).
- **Callers**: the existing `Streaming.SharedLink`/`PhoneCall`
  credential flows are untouched; switching them to this endpoint is a
  separate change.
