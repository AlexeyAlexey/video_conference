# Tasks

## 1. Portal client contract

- [x] 1.1 Update `SignalingAdminAPI.fetch_public_key/1` — `@public_key_path` becomes `/signaling-server-admin/api/public/signaling-server/public-key`, the query param becomes `id`, and the `x-api-key` header plus `api_key/0` are removed; update `signaling_admin_api_test.exs` and `signaling_admin_key_test.exs` to assert the new path, `id` param, and absent header, and verify both test files pass
- [x] 1.2 Update the Req stub assertions in `token_test.exs` (and `shared_link_channel_test.exs` if it asserts the old contract) to expect `id` and no `x-api-key` header; verify `dotenv -e .env.test mix test test/signaling_server/shared_link/token_test.exs` passes

## 2. Configuration and docs

- [x] 2.1 Remove the `signaling_admin_api_key` entry and `SIGNALING_ADMIN_API_KEY` comment from `config/runtime.exs`, keeping `signaling_admin_url` and `signaling_server_host` required; verify the app compiles and boots without the var set
- [x] 2.2 Drop `SIGNALING_ADMIN_API_KEY` from `.env`, `.env.example`, `.env.test`, and `.env.test.example`, and update `AGENTS.md` env var docs (`JWT_PUBLIC_KEY` is test-stub material only); verify `dotenv -e .env.test mix precommit` passes with no warnings
