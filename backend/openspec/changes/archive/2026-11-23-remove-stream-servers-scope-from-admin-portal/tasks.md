# Tasks

## 1. Preserve Stream Service encryption

- [x] 1.1 Move `lib/video_conference/admin_portal/stream_servers/key_encryption.ex` to `lib/video_conference/admin_portal/stream_service/key_encryption.ex`, rename the module to `VideoConference.AdminPortal.StreamService.KeyEncryption`, and update its `@moduledoc` to describe Stream Service API key secret encryption — verify the file exists at the new path and the old one is gone
- [x] 1.2 Update the `KeyEncryption` aliases in `lib/video_conference/admin_portal/stream_service.ex` and `lib/video_conference/admin_portal/stream_service/stream_service_app_api_key.ex` — verify `mix compile` reports no undefined-module warnings
- [x] 1.3 Move `test/lib/video_conference/admin_portal/stream_servers/key_encryption_test.exs` to the stream service test area updated for the new module name — verify `dotenv -e .env.test mix test` passes for the relocated test and `stream_service_test.exs` (including its ciphertext assertions)

## 2. Remove the stream servers scope code

- [x] 2.1 Delete `lib/video_conference/admin_portal/stream_servers.ex` and the remaining files under `lib/video_conference/admin_portal/stream_servers/` (`stream_server.ex`, `public_stream_server_key.ex`), then delete the now-empty directory — verify a repo-wide grep for `AdminPortal.StreamServers` returns no matches outside `StreamServerAdminPortal`
- [x] 2.2 Delete `lib/video_conference_web/admin_portal/live/stream_servers_live.ex` and `lib/video_conference_web/admin_portal/live/public_stream_server_keys_live.ex` — verify `mix compile` succeeds
- [x] 2.3 Remove the `/stream-servers*` live routes and their `/admin/stream-servers*` mirror routes from `lib/video_conference_web/admin_portal/router.ex` (keep the `/stream-service/*` routes) — verify `mix phx.routes VideoConferenceWeb.AdminPortal.Router` no longer lists stream-servers routes
- [x] 2.4 Remove the "Stream servers" sidebar group (`sidebar-stream-servers-link` and `sidebar-public-keys-link`) from `lib/video_conference_web/admin_portal/admin_components.ex` — verify the sidebar still renders the dashboard, known hosts, "Stream Service" group, admin email, settings, and log out on an admin page

## 3. Drop the tables

- [x] 3.1 Generate a migration (`mix ecto.gen.migration drop_stream_servers_and_public_stream_server_keys`) that drops `public_stream_server_keys` before `stream_servers` — verify `mix ecto.migrate` succeeds and `mix ecto.migrations` shows it applied
- [x] 3.2 Verify the drop: after migrating, `Repo.query("SELECT name FROM sqlite_master WHERE name IN ('stream_servers','public_stream_server_keys')")` returns no rows

## 4. Remove obsolete tests and fixtures

- [x] 4.1 Delete `test/lib/video_conference/admin_portal/stream_servers_test.exs`, `test/lib/video_conference/admin_portal/public_stream_server_keys_test.exs`, `test/video_conference_web/admin_portal/live/stream_servers_live_test.exs`, and `test/video_conference_web/admin_portal/live/public_stream_server_keys_live_test.exs` — verify the files are gone
- [x] 4.2 Delete `test/support/fixtures/stream_servers_fixtures.exs` and `test/support/fixtures/public_stream_server_keys_fixtures.exs`, and remove any fixture imports that referenced them — verify `mix compile --warnings-as-errors` (via precommit) reports no unused-import or missing-module errors

## 5. Integration verification

- [x] 5.1 Run `dotenv -e .env.test mix precommit` — verify it finishes clean (compile, format, unused deps, tests)
- [x] 5.2 Manually check the admin portal: the sidebar shows no "Stream servers" group, `/admin/stream-servers` and `/admin/stream-servers/keys` are no longer served, and `/admin/stream-service/apps` still loads — verify by starting the server and visiting the pages (or asserting the routes are absent)
- [x] 5.3 Confirm nothing else depended on the removed scope: grep for `stream_server` outside `stream_server_admin_portal` / `StreamServerAdminPortal` and the shared `Countries` module returns only the migration history and docs — verify the codebase compiles with warnings as errors

## Workflow follow-up

- Archive the change after the project's review requirements are satisfied.
- Verify the archived result syncs the `admin-portal` spec and deletes the `stream-servers` and `stream-server-public-keys` capability specs.
