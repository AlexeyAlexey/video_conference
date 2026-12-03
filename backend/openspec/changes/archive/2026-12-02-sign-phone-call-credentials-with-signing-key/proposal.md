# Proposal

## Why

Phone-call credentials issue `auth_token` JWTs signed by a single private
key from application config (`TELEPHONE_SWITCHBOARD_PRIVET_KEY`), with a
hardcoded `RS256` algorithm and no `kid` header, and point clients at a
stream server taken from `HTTP3_SERVER_*` env config. The stream server
verifies tokens via per-application public keys tracked in the stream
server admin portal, addressed by key id — config-signed tokens cannot be
verified or rotated, and the env-config server can drift from the
portal-managed self app. Conference credentials were migrated to
portal resolution and app signing keys already; the phone-call path is
the last config-key consumer.

## What Changes

- Phone-call credential tokens are signed with the self stream service
  app's first enabled signing key (ordered by `inserted_at`): the JWT
  `kid` header is `application_id/key_id`, its decrypted `private_key`
  signs, and its `algorithm` is the JWT `alg`. Token claims are
  unchanged — `from_host_id`/`to_host_id` remain inside `custom_params`.
- Stream server URI and cert hash come from the self app's remote
  `connection-info` endpoint instead of env config: one `keys` entry per
  requested stream type, keyed `"#{phone_call_id}/#{type}"`, so the
  caller's and callee's separate credential requests resolve to the same
  servers.
- `phone_calls` gains a `country` column (`null: false`, no DB default —
  added via table rebuild; the `PhoneCall` schema carries the
  application-level default `"us"`). The call's stored `country` is the
  `country_code` sent to `connection-info`; nothing provides a
  non-`"us"` value yet.
- A missing self app, missing enabled signing key, failed decrypt, or
  failed `connection-info` resolution fails the credentials request as
  `:service_unavailable`, which `PhoneChannel` surfaces as an error reply
  on both the `call` and `income_call` handlers.
- **BREAKING (ops)**: the env variables `TELEPHONE_SWITCHBOARD_PRIVET_KEY`,
  `HTTP3_SERVER_HOST`, `HTTP3_SERVER_PORT`, and `HTTP3_SERVER_CERT_HASH`
  are removed along with their `:telephone_switchboard` and
  `:stream_server` config blocks; deployments must drop them.
- Dead code removed with them: `AuthToken.generate_token/1` and its
  config-key signer, the `HostPublicKey` stub, and
  `ConnectionCredentials.get_public_key_by_host/1`.

## Capabilities

### New Capabilities

- `phone-call-credentials`: issuance of phone-call stream credentials —
  call-scoped stream server resolution through the self stream service
  app and `auth_token` JWTs signed by the self app's signing key, with
  channel-level failure behavior.

### Modified Capabilities

- None

## Impact

- `lib/video_conference/telephone_switchboard/phone_calls.ex` — resolve
  self credential, signing parameters, and `connection-info` per call;
  build credentials from resolved entries; new `country` handling.
- `lib/video_conference/telephone_switchboard/connection_credentials.ex`
  — `phone_call` clause takes `uri:`, `cert_hash:`, and
  `signing_parameters:`; env-config helpers and
  `get_public_key_by_host/1` removed.
- `lib/video_conference/telephone_switchboard/auth_token.ex` —
  `generate_token/1` and the config-key signer removed.
- `lib/video_conference/telephone_switchboard/host_public_key.ex` —
  deleted.
- `lib/video_conference/telephone_switchboard/phone_calls/phone_call.ex`
  — `country` field with schema default `"us"`.
- `priv/repo/migrations/` — new migration rebuilding `phone_calls` to
  add `country` `null: false` without a DB default.
- `lib/video_conference_web/channels/phone_channel.ex` — handle the
  `:service_unavailable` error from `connection_credentials`.
- `config/runtime.exs`, `config/dev.exs`, `config/test.exs`,
  `config/prod.exs`, `.env.example` — drop the four env vars and their
  config blocks.
- Tests — `phone_calls_test`, `connection_credentials_test`,
  `auth_token_test`, `AuthTokenTestHelper`: verify tokens against the
  signing key's public half and assert the `kid` header; the host-string
  verification clause goes away.
