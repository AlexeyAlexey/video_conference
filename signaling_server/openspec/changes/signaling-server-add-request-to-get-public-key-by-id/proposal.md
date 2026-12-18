# Proposal

## Why

The backend's signaling server admin portal now mints join JWTs whose `kid`
header names the signing key's record id and whose `alg` is that key's
declared algorithm, with claims reshaped around `topic_prefix` /
`topic_postfix` / `application_id` / `host`. The signaling server still
verifies against a single static `JWT_PUBLIC_KEY` env and the old claim
layout, so it cannot verify new tokens at all — and a static key cannot
follow key rotation or distinguish algorithms.

## What Changes

- **BREAKING**: The JWT `kid` header selects the verification key — a bare
  public key id, used verbatim. Tokens without a `kid` (including all
  pre-kid tokens) are rejected; `JWT_PUBLIC_KEY` is removed with no
  fallback (coordinated deploy; old tokens die within their ~1h `exp`).
- Public keys are fetched by `kid` from the signaling server admin portal:
  `GET {SIGNALING_ADMIN_URL}/signaling-server-admin/api/signaling-server/public-key?public_key_id=<kid>`
  with `X-API-Key: SIGNALING_ADMIN_API_KEY`. The response's `key` and
  `algorithm` drive verification — `alg` is no longer hardcoded to RS256.
- Fetched keys are cached in ETS for 60s, keyed by `kid`; failures are
  never cached.
- Claim checks follow the new issuer contract: `topic_prefix` is
  `"shared_link_conference"` (no trailing colon), `topic_postfix` must
  equal the joined topic suffix **and** `application_id/shared_link_id`
  recomposed from claims, `participant_id` stays a required integer,
  `exp` stays required, and `host` must equal a new `SIGNALING_SERVER_HOST`
  env binding the token to this server.
- The channel's conference key becomes the full topic suffix
  `<application_id>/<shared_link_id>`, namespacing rooms per application.
- `SIGNALING_ADMIN_URL`, `SIGNALING_ADMIN_API_KEY`, and
  `SIGNALING_SERVER_HOST` are required env vars — the app refuses to boot
  without them.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `shared-link`: the JWT-authorization requirement is rewritten — static
  env-key verification is replaced by `kid`-driven key resolution via the
  portal, the algorithm comes from the portal rather than a hardcoded
  RS256, the claim contract changes to `topic_prefix`/`topic_postfix`/
  `application_id`/`host`, and the conference is keyed by the application-
  namespaced topic suffix.

## Impact

- **Code**: `lib/signaling_server/shared_link/token.ex`,
  `lib/signaling_server_web/channels/shared_link_channel.ex`,
  `lib/signaling_server/shared_link/channel_state.ex`,
  `lib/signaling_server/application.ex` (supervise the key cache)
- **New modules**: `SignalingServer.SignalingAdminAPI` (portal client) and
  `SignalingServer.Auth.PublicKeyCache` (ETS, 60s TTL)
- **Config**: `config/runtime.exs`, `.env.example`, `.env.test.example` —
  three new required envs; `JWT_PUBLIC_KEY` (and `JWT_PRIVATE_KEY` test
  var usage) removed
- **Tests**: `test/support/shared_link_token_helper.ex`,
  `test/signaling_server/shared_link/token_test.exs`,
  `test/signaling_server_web/channels/shared_link_channel_test.exs` —
  tokens minted with a `kid` header and new claims; portal fetches stubbed
  through a `Req.Test` plug via `:signaling_admin_req_opts`
- **External**: requires the backend's `add-signaling-public-key-endpoint`
  (already merged) and issuers emitting the new claim layout — coordinated
  deploy, no transition period
