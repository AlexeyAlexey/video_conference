# Tasks

## 1. Portal client contract

- [x] 1.1 Update `lib/stream_server/stream_admin_api.ex`: path to `/stream-server-admin/api/public/stream-server/public-key`, query param `id:` (drop `public_key_id`), and remove the `x-api-key` header plus the `AdminApiKey` alias/`api_key/0`; verify `mix compile` succeeds
- [x] 1.2 Update `test/lib/stream_server/auth/stream_admin_key_test.exs` for the new contract (assert `id` param, refute `x-api-key` header); verify `dotenv -e .env.test mix test test/lib/stream_server/auth/stream_admin_key_test.exs` passes
- [x] 1.3 Update `test/lib/stream_server/auth/auth_user_connection_test.exs` portal-params assertion (`public_key_id` → `id`); verify `dotenv -e .env.test mix test test/lib/stream_server/auth/auth_user_connection_test.exs` passes

## 2. Remove API key machinery

- [x] 2.1 Delete `lib/stream_server/auth/admin_api_key.ex` and remove the `StreamServer.Auth.AdminApiKey` child from `lib/stream_server/application.ex`; verify `mix compile` succeeds with no warnings
- [x] 2.2 Delete `test/lib/stream_server/auth/admin_api_key_test.exs`; verify `dotenv -e .env.test mix test` passes

## 3. Environment and docs cleanup

- [x] 3.1 Remove `STREAM_ADMIN_API_KEY` / `STREAM_ADMIN_API_KEY_FILE` from `.env`, `.env.example`, `.env.test`, `.env.test.example` and delete `ssak_key` and `ssak_key.example`; verify no `STREAM_ADMIN_API_KEY` references remain via `grep -rn "STREAM_ADMIN_API_KEY" .`
- [x] 3.2 Update `AGENTS.md` (auth flow step 4 and the env-var table) to describe the unauthenticated public endpoint; verify the documented fetch matches `stream_admin_api.ex`

## 4. Final verification

- [x] 4.1 Run `dotenv -e .env.test mix test` and confirm the full suite passes
