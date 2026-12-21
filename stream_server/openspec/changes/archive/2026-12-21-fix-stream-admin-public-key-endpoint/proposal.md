# Proposal

## Why

The stream server admin portal moved its signing-key lookup to a public
endpoint, but the stream server still calls the old path and contract.
Every portal key fetch currently 404s, so no JWT `kid` can be resolved and
no connection can authenticate. The portal endpoint also no longer
requires an API key, making the stream server's entire key-sourcing
machinery dead code.

## What Changes

- **BREAKING**: Point the key fetch at the real route
  `GET /stream-server-admin/api/public/stream-server/public-key` (the
  current path misses the `/public` segment).
- **BREAKING**: Send the public key id as the `id` query parameter
  (currently `public_key_id`); `kid` is passed verbatim — the stream
  server does not validate its format.
- Remove the `X-API-Key` header from portal requests — the endpoint is
  public and ignores it.
- Remove the whole admin API key machinery: the `AdminApiKey` GenServer,
  its supervisor child, the `STREAM_ADMIN_API_KEY` and
  `STREAM_ADMIN_API_KEY_FILE` env vars, the `ssak_key` files, and their
  tests.

## Capabilities

### New Capabilities

### Modified Capabilities

- `connection-auth`: the key-fetch requirement changes to the public
  endpoint path, the `id` parameter, and no `X-API-Key` header; the
  API-key sourcing requirement is removed because the endpoint no longer
  authenticates callers.

## Impact

- `lib/stream_server/stream_admin_api.ex` — new path, `id` param, no
  header.
- `lib/stream_server/auth/admin_api_key.ex` — deleted.
- `lib/stream_server/application.ex` — `AdminApiKey` child removed.
- Tests: `admin_api_key_test.exs` deleted; `stream_admin_key_test.exs`
  and `auth_user_connection_test.exs` updated for the new param/header
  contract.
- Env/docs: `STREAM_ADMIN_API_KEY*` dropped from `.env`, `.env.example`,
  `.env.test`, `.env.test.example`; `ssak_key`, `ssak_key.example`
  deleted; `AGENTS.md` updated.
- Out of scope: `signaling_server` has the same stale pattern against
  its own public endpoint and is handled separately.
