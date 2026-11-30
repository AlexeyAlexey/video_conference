# Tasks

## 1. Dependencies and environment plumbing

- [x] 1.1 Add `{:req, "~> 0.5"}` to `mix.exs` deps and run `mix deps.get`; verify `mix compile` succeeds
- [x] 1.2 Add `STREAM_ADMIN_URL` and `STREAM_ADMIN_API_KEY` to `.env`, `.env.example`, `.env.test`, `.env.test.example`, removing the retired `JWT_LOCAL_HOST_*` entries; verify `dotenv -e .env.test mix test` still boots the app

## 2. Portal client and key cache

- [x] 2.1 Create `StreamServer.Auth.StreamAdminKey` (`fetch/2` issuing the `GET .../public-key` request with `X-API-Key`, merging `Application.get_env(:stream_server, :stream_admin_req_opts, [])` into Req opts; 200+binary `key`/`algorithm` → `{:ok, key, algorithm}`, anything else → `{:error, "public key cannot be fetched"}`); verify with `Req.Test` stub tests covering 200, non-200, and missing fields
- [x] 2.2 Create `StreamServer.Auth.PublicKeyCache` (GenServer-owned named ETS, `lookup/1` caller-side with monotonic lazy expiry, `put/3`, `@ttl_ms 60_000`); verify unit tests for hit, expiry-miss, and no-cache-on-miss
- [x] 2.3 Add `PublicKeyCache` to `StreamServer.Application` children before `Wtransport.Supervisor`; verify `Supervisor.which_children(StreamServer.Supervisor)` lists it after app boot

## 3. Auth pipeline rewrite

- [x] 3.1 Change `StreamServer.AuthToken.verify_token/2` to `verify_token/3` accepting the algorithm; verify a token signed with RS256 and one with ES256 both verify against their public halves
- [x] 3.2 Rewrite `StreamServer.AuthUserConnection`: `Joken.peek_header/1` → split `kid` on `/` into `{app_id, key_id}` (no format checks) → cache lookup or `StreamAdminKey.fetch/2` → `verify_token/3` → claims, returning `room_id: app_id <> "/" <> room_id`; verify `Req.Test`-stubbed tests for: valid kid token → `{:ok, ...}` with namespaced room_id; missing kid → reject; malformed kid → reject without HTTP call; portal error → reject; bad signature → reject; second same-kid request served from cache (stub call count stays 1)
- [x] 3.3 Delete `lib/stream_server/auth/trusted_host.ex` and `lib/stream_server/auth/host_public_key.ex`; verify `mix compile --warnings-as-errors` and the full test suite pass

## 4. Legacy tests and docs

- [x] 4.1 Rewrite `test/lib/stream_server/auth/auth_user_connection_test.exs` for the kid flow and update `connection_handler_test.exs` (tokens signed with a `kid` header, portal stubbed, room-id assertions carry the `app_id/` prefix); verify `dotenv -e .env.test mix test` is green
- [x] 4.2 Update `AGENTS.md` — auth flow section (`kid` → portal fetch → cache → verify), required env vars (`STREAM_ADMIN_URL`, `STREAM_ADMIN_API_KEY`, drop `JWT_LOCAL_HOST_*`); verify the documented setup matches `.env.example`
- [x] 4.3 Run `mix format --check-formatted` and `dotenv -e .env.test mix test`; verify both clean
