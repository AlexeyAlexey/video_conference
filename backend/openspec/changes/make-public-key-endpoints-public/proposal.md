# Proposal

## Why

The `public-key` endpoints on the stream server and signaling server
admin portals serve only public key material — data that exists to be
distributed so remote servers can verify join JWTs. Requiring `ssak_` /
`sigak_` API-key authentication adds a credential to manage for no
security benefit; verification keys are public by design (the same
reason OIDC JWKS endpoints are unauthenticated). Making the endpoints
public lets any server resolve a JWT `kid` to verification material
without holding a portal credential.

## What Changes

- **BREAKING** Move both public-key endpoints behind a `/api/public/`
  path segment and drop authentication entirely:
  - `GET /stream-server-admin/api/stream-server/public-key` →
    `GET /stream-server-admin/api/public/stream-server/public-key`
  - `GET /signaling-server-admin/api/signaling-server/public-key` →
    `GET /signaling-server-admin/api/public/signaling-server/public-key`
- Both routes move out of the `[:api, ApiKeyAuth]` pipeline scope into
  a `pipe_through [:api]`-only scope; an `X-API-Key` header sent by an
  existing caller is ignored entirely (a bogus secret still gets 200).
- Controllers move into a `Public` namespace mirroring the URL —
  `VideoConferenceWeb.StreamServerAdminPortal.Public.PublicKeyController`
  and `VideoConferenceWeb.SignalingServerAdminPortal.Public.PublicKeyController`
  under `controllers/public/` — instead of the flat
  `*PublicController` suffix convention.
- The credential-type check (`ssak_`-only / `sigak_`-only) is removed
  from both controllers.
- The stream-server controller is normalized to the four-file JSON API
  pattern (thin controller + `PublicKeyJSON` + `PublicKeyValidations` +
  `PublicKeyErrorJSON`), matching the signaling side's existing
  siblings.
- **BREAKING** Rename the request param and the echoed response field
  from `public_key_id` to `id`: `?id=<uuid>` → `%{id, key, algorithm}`.
  The `key`/`algorithm` fields are unchanged.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `stream-server-api`: the public key endpoint becomes unauthenticated
  — remove the `ssak_`-only requirement, drop "authenticated" from its
  scenarios, scope the X-API-Key requirement to authenticated
  endpoints, and add public-access semantics (no credentials, header
  ignored).
- `signaling-server-api`: same change — remove the `sigak_`-only
  requirement, drop "authenticated" from its scenarios, scope the
  X-API-Key requirement to authenticated endpoints, and add
  public-access semantics.

## Impact

- **Code**: `lib/video_conference_web/{stream_server,signaling_server}_admin_portal/controllers/public/` (new dirs), both portal `router.ex` files; the stream-server controller gains three sibling modules.
- **Tests**: both `public_key_controller_test.exs` files move under `controllers/public/`; the four auth tests per side are replaced by an "ignores X-API-Key" test; `@path` updates.
- **Docs**: `README.md` endpoint table (path + credential column → public).
- **External callers**: remote stream/signaling servers must update the URL they call and rename `public_key_id` → `id` in both the query param and the parsed response body; they may keep sending `X-API-Key` (ignored) or drop it.
