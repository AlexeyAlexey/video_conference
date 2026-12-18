# Proposal

## Why

Phone-call stream credentials are the last holdout still resolving
servers via the remote `connection-info` endpoint and signing join
tokens locally with the self app's published signing key. The
shared-link flow already delegates both steps to the stream service's
`connection-credentials` endpoint; aligning phone calls with it removes
the duplicated local signing path, drops the requirement that the self
app carry a published signing key, and puts all join-token minting in
one place — the stream service portal.

## What Changes

- `Streaming.PhoneCall.connection_credentials/1` is re-shaped to
  `(phone_call_id:, country_code:, participant_id:, stream_types:)`,
  mirroring `Streaming.SharedLink.connection_credentials/1`, and
  delegates to the remote `connection-credentials` endpoint via
  `AdminPortal.StreamService.RestAPI` instead of resolving
  connection info and signing tokens locally.
- The resolution key changes from `<phone_call_id>/<stream_type>` to
  `phone_call/<stream_type>/<phone_call_id>`, matching the
  `conference/<type>/<link_id>` convention.
- **BREAKING** (token contract): join tokens are signed by the remote
  portal's signing key (`kid` = portal key record id) instead of the
  self app's published key (`kid` = `<application_id>/<key_id>`), and
  carry the endpoint's claim set (`room_id`, `stream_type`,
  `participant_id`, `application_id`, `host`, `exp`) — the
  `custom_params` call metadata (`from`, `to`, `direction`,
  `called_at`, `phone_call_id`) is no longer embedded.
- `participant_id` keeps its current semantics — the requesting
  party's own phone (`from` for `outcome`, `to` for `income`).
- **BREAKING** (URI shape): `switchboard_<type>_uri` uses the
  endpoint's `"https://<host>?auth_token=<jwt>"` form without the
  trailing `/<type>` path segment.
- `country_code` becomes an explicit input, passed `"any"` for now;
  the call's stored country is no longer consulted for resolution.
- The now-unused `Streaming.ConnectionInfo`,
  `Streaming.ConnectionCredentials`, and `Streaming.AuthToken`
  modules are removed.

## Capabilities

### New Capabilities

### Modified Capabilities

- `phone-call-credentials`: credentials are resolved through the
  remote `connection-credentials` endpoint (portal-signed tokens)
  instead of `connection-info` plus local signing; the key format,
  participant id semantics, resolution country, token claims, and URI
  shape all change.

## Impact

- `lib/video_conference/streaming/phone_call/connection_credentials.ex`
  — rewritten to call `RestAPI.connection_credentials/3` and adapt
  endpoint entries (matching `Streaming.SharedLink.ConnectionCredentials`).
- `lib/video_conference/streaming/phone_call.ex` — facade signature
  updated.
- `lib/video_conference/telephone_switchboard/phone_calls.ex` —
  derives `participant_id` from direction (`outcome` → `to`,
  `income` → `from`) and calls the new signature with
  `country_code: "any"`.
- Removed: `lib/video_conference/streaming/connection_info.ex`,
  `lib/video_conference/streaming/connection_credentials.ex`,
  `lib/video_conference/streaming/auth_token.ex` and their tests.
- Channel responses (`PhoneChannel` `call` / `income_call` replies)
  keep the same `switchboard_<type>_uri` /
  `switchboard_<type>_server_cert_hash` envelope — no client-side
  change expected.
- Operational: phone calls stop depending on a published self-app
  signing key; they now depend on the remote deployment having an
  enabled portal signing key.
