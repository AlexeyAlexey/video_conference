# Tasks

## 1. Data layer

- [x] 1.1 Create migration for `stream_service_apps` (custom-entry binary id, `name`, `host`, `lock_version` default 1, `deleted_at` utc_datetime_usec, timestamps; partial unique index on `name WHERE deleted_at IS NULL`) and `stream_service_app_api_keys` (autogen binary id, `name`, `stream_service_app_id` FK, `api_key`, `lock_version` default 1, `deleted_at`, timestamps) in `priv/repo/migrations`; verify `dotenv -e .env.test mix ecto.migrate` succeeds
- [x] 1.2 Create `StreamService.StreamServiceApp` schema with create changeset (casts `id`, `name`, `host`; validates uuid format for `id`, URI-with-host for `host`, name uniqueness) and per-field `name_changeset`/`host_changeset` with `optimistic_lock`; verify with context tests in `test/video_conference/admin_portal/stream_service_test.exs`
- [x] 1.3 Create `StreamService.StreamServiceAppApiKey` schema (casts `name`, `api_key` plaintext, `stream_service_app_id`; encrypts `api_key` via `AdminPortal.StreamServers.KeyEncryption` before insert; `name_changeset` and delete changeset with `optimistic_lock`); verify ciphertext round-trips via `decrypt` in tests

## 2. StreamService context

- [x] 2.1 Implement `VideoConference.AdminPortal.StreamService` with `list_apps/1` (search opt), `get_app!/1`, `create_app/1`, `rename_app/2`, `edit_app_host/2`, `change_app/2`, `delete_app/1` — all excluding `deleted_at` rows; verify with `stream_service_test.exs` covering create/rename/host-edit/duplicate-name/deleted-name-reuse
- [x] 2.2 Implement key functions: `list_api_keys/1`, `get_api_key!/1`, `create_api_key/1`, `rename_api_key/2`, `change_api_key/2`, `delete_api_key/1` (sets `deleted_at` + NULLs `api_key` in one update), `decrypt_api_key/1`; verify wipe-on-delete and stale `lock_version` failure in tests
- [x] 2.3 Implement `delete_app/1` cascade — soft-delete app + all its keys and NULL their `api_key` in one `Repo.transaction`; verify cascade in tests
- [x] 2.4 Add `StreamServiceFixtures` under `test/support/fixtures/` (app and api_key fixtures); verify fixtures used by the context tests above
- [x] 2.5 Add `enabled` boolean to `stream_service_app_api_keys` with a partial unique index enforcing one enabled key per app; `enable_api_key`/`disable_api_key`, add-modal checkbox, and list toggle; verify in tests

## 3. RestAPI client

- [x] 3.1 Implement `StreamService.RestAPI` with `available_countries/2` and `connection_info/3` taking an app (base URL from `app.host`) and key (decrypted secret as `X-API-Key`), calling `GET {host}/stream-server-admin/api/application/available-countries` and `GET {host}/stream-server-admin/api/application/connection-info` with repeated `country_codes` params via Req; verify with tests against a stubbed HTTP server (bypass-style test plug or `Req` `plug:` option) asserting path, params, and header
- [x] 3.2 Map responses to `{:ok, body}` / `{:error, status, body}` tuples without raising on 400/401/422; verify each status in the stubbed tests

## 4. Admin UI — sidebar and routes

- [x] 4.1 Add `/admin/stream-service/apps`, `/admin/stream-service/apps/api-keys` live routes inside the `:admin` live_session plus `/admin`-prefixed mirror routes; verify a LiveView at each path mounts (live test or `route_info` check)
- [x] 4.2 Add "Stream Service" sidebar item with "Apps" and "API Keys" sub-items in `AdminComponents.admin_sidebar` (ids `sidebar-stream-service-*`); verify links render in a LiveView test

## 5. Apps page

- [x] 5.1 Implement `AdminPortal.StreamServiceAppsLive` index at `/admin/stream-service/apps`: list non-deleted apps, add modal (id/name/host), per-field rename and host-edit modals, delete with confirmation modal; verify LiveView tests for list/add/rename/host-edit inline errors
- [x] 5.2 Verify delete flow in LiveView test: confirming delete removes the app and cascade-deletes its keys (assert via context, not implementation)

## 6. API Keys page

- [x] 6.1 Implement `AdminPortal.StreamServiceApiKeysLive` at `/admin/stream-service/apps/api-keys`: required `DropdownComponent` app filter reflected in `?app_id=`, prompt state when unselected, keys list per app; verify LiveView tests for prompt/empty/filtered states
- [x] 6.2 Add-key modal (name + secret paste field, app read-only), per-field rename, delete with confirmation; verify tests covering add stores ciphertext (never renders plaintext), rename, and delete removes the row

## 7. Verification

- [x] 7.1 Run `dotenv -e .env.test mix precommit` and fix all compile/format/test issues until clean
