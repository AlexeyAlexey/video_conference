# Proposal

## Why

`Streaming.SharedLink.ConnectionCredentials` still resolves servers
through the remote `connection-info` endpoint and mints join JWTs
locally with the self app's published signing key. The portal's
`connection-credentials` endpoint
(`POST /stream-server-admin/api/application/connection-credentials`)
now does resolution and signing in one call — the same delegation the
signaling side already made in `Signaling.SharedLink.ConnectionCredentials`.
Moving to it removes local minting from the shared-link path and makes
the portal's signing keys the single issuer.

## What Changes

- `AdminPortal.StreamService.RestAPI` gains
  `connection_credentials/3` — POST `…/connection-credentials` with
  `%{keys: [...], participant_id: ...}`, same response mapping as
  `connection_info/3`.
- `Streaming.SharedLink.ConnectionCredentials.execute/1` becomes a
  thin credential-resolve → remote-call → adapt pipeline, mirroring
  `Signaling.SharedLink.ConnectionCredentials`: per requested stream
  type it sends `%{key: "conference/<type>/<link_id>", country_code:,
  stream_type: <type>}` and adapts each returned entry to
  `switchboard_<type>_uri` (the entry's `uri` used verbatim —
  `"https://<host>?auth_token=<jwt>"`, no `/<type>` path segment) and
  `switchboard_<type>_server_cert_hash`.
- **BREAKING (tokens)**: join JWTs are signed by the portal's signing
  key (`kid` = signing key record id) instead of the self app's
  published key (`kid` = `<application_id>/<key_id>`). Tokens lose the
  `custom_params` claims (`connection_type`, `stream_type`).
- **BREAKING (response)**: the `event` stream type is no longer
  requested — `stream_server_event_uri` and
  `stream_server_event_server_cert_hash` in the public response become
  `null`. The endpoint's accepted `stream_type` enum
  (`video`/`audio`/`any`) has no `event`, and the frontend never reads
  the event fields.
- `SharedLinkPublicController` drops `"event"` from its hardcoded
  `stream_types:` lists; `SharedLinkPublicJSON` keeps its field
  mapping (event keys simply resolve to `nil`).
- Dead code removed: `Streaming.ConnectionCredentials` loses its only
  `"conference"` caller — the conference clause, the fallback error
  clause, and their test coverage are deleted.
- `Streaming.ConnectionInfo`, `StreamService.self_signing_parameters/0`,
  `Streaming.AuthToken`, and the `phone_call` clause of
  `Streaming.ConnectionCredentials` stay — phone-call credentials
  need `custom_params` claims the endpoint cannot express.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `conference-credentials`: stream credentials resolve through the
  remote `connection-credentials` endpoint (not `connection-info`),
  the request `key` is `conference/<type>/<link_id>` with a separate
  `stream_type` field, join tokens are portal-signed (`kid` = signing
  key record id, no `custom_params`), `stream_server_<type>_uri` is
  the endpoint's `uri` verbatim (no `/<type>` path segment), and only
  `video`/`audio` credentials are issued — `event` fields are `null`.

## Impact

- `lib/video_conference/admin_portal/stream_service/rest_api.ex` —
  new `connection_credentials/3`.
- `lib/video_conference/streaming/shared_link/connection_credentials.ex`
  — rewritten as a thin remote client.
- `lib/video_conference/streaming/connection_credentials.ex` —
  `conference` clause + fallback deleted.
- `lib/video_conference_web/controllers/shared_link_public_controller.ex`
  — `stream_types` lists become `["audio", "video"]`.
- Test seams: `StreamServiceFixtures` gains a
  `stub_connection_credentials` helper modeled on the signaling
  `stub_shared_link_credentials`; the shared-link credentials test is
  rewritten to stub the remote call.
- Out of scope (deliberate): the stream server cannot yet verify
  portal-signed tokens — its `kid` resolution expects
  `<app_id>/<key_id>` against the application public-key endpoint, and
  portal signing keys are distributed out-of-band. That trust path is
  a separate (cross-repo) change.
- No frontend changes: `switchboard_<type>_uri` keeps its key name and
  the event fields were already unread.
