# Proposal

## Why

Third-party applications integrating with the signaling service need a
way to obtain per-participant connection credentials — which signaling
server to reach, which topic to join, and a signed JWT proving the
join is authorized. Today that capability exists only inside the
backend's own shared-link flow, minted from environment configuration.
The signaling server admin portal already registers applications,
assigns signaling servers to them, and manages JWT signing keys, but
exposes no API at all — this endpoint is its first remote-facing
surface.

## What Changes

- Add `POST /signaling-server-admin/api/application/shared-link-connection-credentials`,
  the first `[:api, ApiKeyAuth]` route in the signaling server admin
  portal router, accepting only `saak_` application credentials.
- The endpoint serves only applications whose `channel_name` is
  `shared_link_conference`; other channels are rejected.
- Resolve a signaling server for the request by country-filtered
  rendezvous selection over the application's assigned pool
  (`country_code` ISO alpha-2 or the `"any"` wildcard), keyed by
  `channel_name/application_id/shared_link_id` so every participant of
  a shared link lands on the same server.
- Mint a join JWT signed by the portal's first enabled, non-deleted
  signing key (`kid` = key id, `alg` = key's algorithm), carrying
  `topic_prefix`, `topic_postfix`, `shared_link_id`, `participant_id`, `application_id`, `host`, and a
  caller-supplied `exp` (the controller defaults it to now + 1 hour).
- Return `{uri, topic, token, country_code}`; `uri` is built from the
  selected server's `host` and a configured socket scheme
  (`ws`/`wss`, default `wss`).
- Extend `saak_` credential lookup in `ApiKeyAuth` to require the
  credential's owning application to be enabled — same rule the stream
  portal already applies to `aak_` keys.
- Document the endpoint and a `shared_link_id` sensitivity note in the
  README.

## Capabilities

### New Capabilities

- `application-connection-credentials`: Issues signaling server
  connection credentials to an authenticated application over the
  signaling server admin portal API — channel-gated, country-resolved
  server selection, and a JWT signed by a portal signing key.

### Modified Capabilities

- `signaling-server-api`: Extend the `X-API-Key` authentication
  requirement so an `saak_` credential's lookup also requires its
  owning application to be enabled, matching the stream portal's rule
  for `aak_` keys.

## Impact

- **Routes**: new `[:api, ApiKeyAuth]` scope in
  `VideoConferenceWeb.SignalingServerAdminPortal.Router`.
- **Web layer**: `Applications.SharedLinkConnectionCredentialsController` plus
  its `SharedLinkConnectionCredentialsJSON` / `SharedLinkConnectionCredentialsValidations` /
  `SharedLinkConnectionCredentialsErrorJSON` siblings under
  `lib/video_conference_web/signaling_server_admin_portal/controllers/`.
- **Context layer**: `Applications.authenticated_application/1`,
  `Applications.signaling_servers/1` (country pool query),
  `Applications.shared_link_connection_credentials/1`, and
  `get_api_key_by_prefix(prefix, :application_enabled)` in
  `SignalingServerAdminPortal.Applications`; a first-enabled-key
  selector + decrypt in `SignalingServerAdminPortal.SigningKeys`; a
  JWT signer module for portal signing keys.
- **Auth plug**: `SignalingServerAdminPortal.ApiKeyAuth` switches the
  `saak` lookup to the application-enabled variant — a credential on a
  disabled application fails as 401, indistinguishable from unknown.
- **Docs**: `README.md` gains a signaling portal API section.
- **Not in scope**: the `sigak_` endpoint serving signing public keys
  to signaling servers (separate change); rewiring the backend's own
  shared-link flow to consume this endpoint; admin UI changes.
