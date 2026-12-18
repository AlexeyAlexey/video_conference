# Proposal

## Why

The signaling server admin portal mints join JWTs whose `kid` header is the
signing key's record id, but remote signaling servers have no way to fetch the
public half of a key to verify those tokens. The stream server admin portal
already solves the identical problem with
`GET /stream-server-admin/api/stream-server/public-key`; the signaling side
needs the same endpoint.

## What Changes

- Add `GET /signaling-server-admin/api/signaling-server/public-key?public_key_id=<uuid>`
  to the signaling server admin portal, served to `sigak_` (signaling server)
  credentials only.
- Add `SigningKeys.get_enabled_signing_key/1` to the
  `SignalingServerAdminPortal.SigningKeys` context — resolves an enabled,
  non-deleted signing key by id, returning `{:error, :not_found}` otherwise.
- Add a `PublicKeyController` following the project's four-piece JSON API
  controller pattern (`PublicKeyJSON`, `PublicKeyValidations`,
  `PublicKeyErrorJSON` siblings).

## Capabilities

### New Capabilities

### Modified Capabilities

- `signaling-server-api`: add endpoint requirements — `sigak_`-only access,
  public key resolution by `public_key_id`, and not-found semantics — mirroring
  the public-key requirements already in `stream-server-api`.

## Impact

- `lib/video_conference/signaling_server_admin_portal/signing_keys.ex` — new
  `get_enabled_signing_key/1`.
- `lib/video_conference_web/signaling_server_admin_portal/router.ex` — new
  `[:api, ApiKeyAuth]` scope serving the endpoint.
- `lib/video_conference_web/signaling_server_admin_portal/controllers/` — four
  new modules (controller + JSON/Validations/ErrorJSON siblings).
- `test/video_conference_web/signaling_server_admin_portal/controllers/` — new
  controller test mirroring the stream-side public key test.
- This is the first endpoint that consumes `sigak_` credentials; existing
  `saak_`-only endpoints are unaffected.
