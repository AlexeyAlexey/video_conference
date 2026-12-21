# Proposal

## Why

The signaling server admin portal moved its signing-key lookup to a
public endpoint, but this server still calls the old path and contract.
Every portal key fetch currently 404s, so no JWT `kid` can be resolved
and no shared-link join can be authorized. The portal endpoint also no
longer requires an API key, making this server's API-key configuration
dead weight.

## What Changes

- **BREAKING**: Point the key fetch at the real route
  `GET /signaling-server-admin/api/public/signaling-server/public-key`
  (the current path misses the `/public` segment).
- **BREAKING**: Send the public key id as the `id` query parameter
  (currently `public_key_id`); `kid` is passed verbatim — the server
  does not validate its format.
- Remove the `X-API-Key` header from portal requests — the endpoint is
  public and ignores it.
- Remove the `SIGNALING_ADMIN_API_KEY` env var: it is no longer
  required at boot and is dropped from `.env`, `.env.example`,
  `.env.test`, `.env.test.example`, and `config/runtime.exs`.

## Capabilities

### New Capabilities

### Modified Capabilities

- `shared-link`: the key-fetch requirement changes to the public
  endpoint path, the `id` parameter, and no `X-API-Key` header; the
  boot-configuration requirement drops `SIGNALING_ADMIN_API_KEY`
  because the endpoint no longer authenticates callers.

## Impact

- `lib/signaling_server/signaling_admin_api.ex` — new path, `id`
  param, no `x-api-key` header.
- `config/runtime.exs` — `signaling_admin_api_key` no longer read.
- Env files: `SIGNALING_ADMIN_API_KEY` dropped from `.env`,
  `.env.example`, `.env.test`, `.env.test.example`.
- Tests: `signaling_admin_api_test.exs`, `signaling_admin_key_test.exs`,
  and `token_test.exs` updated for the new path/param/no-header
  contract.
- `AGENTS.md` — env var documentation updated.
- Out of scope: `stream_server` already made the equivalent change;
  the backend portals are unchanged.
