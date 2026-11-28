# Proposal

## Why

Connection JWTs are verified against a single public key from an
environment variable, selected by a `host` claim mapped through a
hardcoded trusted-host table. The backend now signs conference
credentials with per-application signing keys published to the stream
server admin portal and stamps the JWT `kid` header as
`application_id/key_id` — the stream server must resolve that `kid`
against the portal to pick the right verification key, or the new
tokens cannot authenticate at all.

## What Changes

- JWT `kid` header (`application_id/key_id`, unverified format)
  replaces the `host` claim as the key selector. `Joken.peek_header/1`
  extracts it without verifying the signature first.
- **BREAKING**: tokens carrying the old `host` claim shape (including
  `phone_call` credentials) are no longer accepted — there is no
  fallback to env-var keys.
- A portal client fetches the public key from
  `GET {STREAM_ADMIN_URL}/stream-server-admin/api/stream-server/public-key`
  with `application_id`/`public_key_id` query params and the
  `X-API-Key: STREAM_ADMIN_API_KEY` header. The response's `key` (PEM)
  and `algorithm` drive verification, so `RS256` is no longer
  hardcoded.
- Fetched keys are cached in a short-TTL (60s) ETS table keyed by
  `kid`; only successful responses are cached, entries expire lazily
  on read, so a disabled key stops working within the TTL.
- The effective room id becomes `application_id/room_id` — the
  `application_id` from `kid` prefixes the claim's `room_id`, giving
  per-application isolation of PubSub topics.
- New env vars `STREAM_ADMIN_URL` (backend base URL) and
  `STREAM_ADMIN_API_KEY` (an `ssak_` stream-server credential);
  `JWT_LOCAL_HOST_PUBLIC_KEY` and `JWT_LOCAL_HOST_SECRET_KEY` are
  retired, along with the `TrustedHost`/`HostPublicKey` modules.
- `verify_token` gains an algorithm parameter instead of hardcoding
  `RS256`.

## Capabilities

### New Capabilities

- `connection-auth`: verifies connection JWTs by resolving the `kid`
  header (`application_id/key_id`) to a public key fetched from the
  stream server admin portal (with short-TTL caching), verifying the
  signature with the key's declared algorithm, and deriving the
  application-namespaced room id, participant id, and stream type
  from the claims.

### Modified Capabilities

- None

## Impact

- `lib/stream_server/auth/auth_user_connection.ex` — rewritten
  pipeline: `kid` extraction → cache/portal fetch → verify →
  namespaced room id.
- `lib/stream_server/auth/auth_token.ex` — `verify_token` takes an
  algorithm argument.
- New modules: `StreamServer.Auth.StreamAdminKey` (portal client),
  `StreamServer.Auth.PublicKeyCache` (ETS TTL cache, supervised).
- Deleted: `lib/stream_server/auth/trusted_host.ex`,
  `lib/stream_server/auth/host_public_key.ex`.
- `lib/stream_server/application.ex` — cache process added to the
  supervision tree.
- `mix.exs` — new `{:req, ...}` dependency (portal HTTP client,
  `Req.Test` for stubbing in tests).
- `config/runtime.exs`, `.env`, `.env.example`, `.env.test`,
  `.env.test.example` — `STREAM_ADMIN_URL` + `STREAM_ADMIN_API_KEY`
  added; `JWT_LOCAL_HOST_*` vars removed.
- `test/` — auth tests rewritten: tokens signed with a `kid` header,
  portal responses stubbed via `Req.Test`, room-id assertions gain
  the `application_id/` prefix.
- `AGENTS.md` — authentication flow and environment-variable docs
  updated.
- Operational: each deployed stream server needs an `ssak_` API key
  issued by the portal and must be assigned to every application it
  serves, or all connection auth fails (403).
