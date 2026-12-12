# Tasks

## 1. Repository and configuration wiring

- [x] 1.1 Add `VideoConference.SignalingServerAdminPortal.Repo` (`priv: "priv/signaling_server_admin_portal_repo"`, `migration_timestamps: [type: :utc_datetime]`); register it in `ecto_repos` in `config/config.exs`, set `database: System.get_env("SIGNALING_SERVER_ADMIN_DATABASE_PATH")` in `config/dev.exs` and `config/runtime.exs`, the same plus `pool: Ecto.Adapters.SQL.Sandbox` in `config/test.exs`; add the env var to `.env` and `.env.test` — verify `dotenv -e .env mix ecto.create` creates the portal database
- [x] 1.2 Add the Repo to the `children` list in `lib/video_conference/application.ex` and to the sandbox repo lists in `test/test_helper.exs` and `test/support/data_case.ex` — verify `dotenv -e .env.test mix test` boots with all three repos in sandbox mode

## 2. Portal database schema

- [x] 2.1 Create `priv/stream_server_admin_portal_repo`-style migration `create_admins_auth_tables` under `priv/signaling_server_admin_portal_repo/migrations/` (admins + admin_tokens tables, ported from the stream-server portal's `20261030100000` migration) — verify `mix ecto.migrations` lists it for the new repo
- [x] 2.2 Create the seed-default-admin migration (ported from `20261030100100`) that inserts `admin@admin.com`/`admin` idempotently — verify `dotenv -e .env mix ecto.migrate` seeds the admin and re-running migrate creates no duplicate

## 3. Accounts context port

- [x] 3.1 Port `accounts/admin.ex`, `accounts/token.ex`, `accounts/scope.ex` to `VideoConference.SignalingServerAdminPortal.Accounts.*` against the new Repo — verify the modules compile and schemas map to the portal tables
- [x] 3.2 Port `accounts.ex` (get/get-and-verify admin, register, change/update password with token invalidation, session token generate/get/delete) — verify with `test/lib/video_conference/signaling_server_admin_portal/accounts_test.exs` ported from the stream-server portal's accounts test and passing under `dotenv -e .env.test mix test`
- [x] 3.3 Add `SignalingServerAdminPortalFixtures` under `test/support/fixtures/` (admin + token helpers, ported from `stream_server_admin_portal_fixtures.exs`) — verify fixtures create admins/tokens in the portal database

## 4. Authentication routes and controller

- [x] 4.1 Port `admin_auth.ex` to `VideoConferenceWeb.SignalingServerAdminPortal.AdminAuth` with session key `:signaling_server_admin_token`, redirects to `/signaling-server-admin`, and the `on_mount` hooks (`mount_current_scope`, `ensure_authenticated`, `admin_sidebar`, `redirect_if_authenticated`) — verify plugs behave per spec via ported conn tests
- [x] 4.2 Port `session_controller.ex`, `session_html.ex`, `session_html/log_in.html.heex` (new/create/delete/update_password actions) — verify `test/video_conference_web/signaling_server_admin_portal/controllers/session_controller_test.exs` covers sign-in success/failure, sign-out, and password change, all passing
- [x] 4.3 Create `VideoConferenceWeb.SignalingServerAdminPortal.Router` (`:browser` pipeline with `fetch_current_scope_for_admin`, `redirect_if_admin_is_authenticated` + `require_authenticated_admin` scopes) and add `forward "/signaling-server-admin", VideoConferenceWeb.SignalingServerAdminPortal.Router` to `lib/video_conference_web/router.ex` — verify `mix phx.routes` lists the portal routes and unauthenticated `GET /signaling-server-admin` redirects to `/signaling-server-admin/log-in`

## 5. LiveView portal shell

- [x] 5.1 Port `admin_components.ex` (collapsible sidebar, brand bar, stub nav: dashboard link, settings link, admin email, no-JS log-out form) — verify sidebar renders only for authenticated admins per spec scenarios
- [x] 5.2 Port `dashboard_live.ex` and `settings_live.ex` into a `live_session :signaling_server_admin` with the three `on_mount` hooks, plus the `/signaling-server-admin`-prefixed mirror `live` routes with the explanatory comment — verify `test/.../live/dashboard_live_test.exs` and `settings_live_test.exs` (ported) pass, including password-change-expires-all-sessions
- [x] 5.3 Verify manually that the LiveView mount over the public path does not reload-loop (the mirror-route caveat) — sign in, open `/signaling-server-admin` and `/signaling-server-admin/settings`, confirm the LV channel connects

## 6. Integration check

- [ ] 6.1 Run `dotenv -e .env.test mix precommit` and fix any warnings-as-errors, unused deps, formatting, or test failures — verify it exits clean

## Workflow follow-up

- Archive the change after the project's review requirements are satisfied (`/openspec-archive-change`).
- Verify the archived result.
