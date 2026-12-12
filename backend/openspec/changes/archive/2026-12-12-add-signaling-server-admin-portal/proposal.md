# Proposal

## Why

Signaling servers (the `ws://` endpoints participants join for shared-link conferences) currently exist only as static environment configuration (`SIGNALING_SERVER_URL`, `SIGNALING_SERVER_PRIVATE_KEY`). Before the portal can manage signaling servers and access to them, it needs its own foundation: an isolated administrative web portal with dedicated storage and email/password authentication, mirroring the proven stream-server admin portal structure so domain features can be layered on later.

## What Changes

- Add a new admin portal mounted at `/signaling-server-admin`, forwarded from the main router to a dedicated `VideoConferenceWeb.SignalingServerAdminPortal.Router`.
- Add a dedicated `VideoConference.SignalingServerAdminPortal.Repo` (SQLite) with its own migrations directory `priv/signaling_server_admin_portal_repo/`, keeping portal data physically isolated from the main application database and from the stream-server portal database.
- Implement email/password portal admin authentication only: portal sign-in page (controller-rendered plain HTML), sign-out, and password change — ported from the stream-server admin portal's `Accounts`/`AdminAuth`/`SessionController`/`SettingsLive` implementation.
- Seed a default portal admin account (`admin@admin.com` / `admin`) via a portal-database migration.
- Render authenticated portal pages with the same responsive layout and collapsible sidebar mechanics as the stream-server portal, with a stub navigation (dashboard, settings, admin email, log out).
- Use LiveView for authenticated pages (`DashboardLive`, `SettingsLive`) inside a `live_session`, including the `/signaling-server-admin`-prefixed mirror `live` routes required for LiveView `route_info` resolution behind `forward`.
- Out of scope for this change: signaling server records, API keys, key management, applications, event store, and any portal JSON API surface. Signaling runtime behavior (`SIGNALING_SERVER_URL`/`SIGNALING_SERVER_PRIVATE_KEY`, join JWT minting) is unchanged.

## Capabilities

### New Capabilities

- `signaling-server-admin-portal`: Isolated administrative web portal for signaling-server management, covering its dedicated database, mount path, portal admin authentication (sign-in, sign-out, password change, session scope), and authenticated portal shell (dashboard, settings, collapsible sidebar navigation).

### Modified Capabilities

<!-- No existing capability requirements change: repo/config/supervision wiring is implementation detail, and the signaling runtime keeps reading env config. -->

## Impact

- **New code**: `lib/video_conference/signaling_server_admin_portal/` (Repo, Accounts context, Admin/Token/Scope schemas), `lib/video_conference_web/signaling_server_admin_portal/` (Router, AdminAuth, AdminComponents, SessionController + HTML, DashboardLive, SettingsLive), `priv/signaling_server_admin_portal_repo/migrations/`.
- **Modified code**: `lib/video_conference_web/router.ex` (new `forward`), `lib/video_conference/application.ex` (new Repo child), `config/{config,dev,test,runtime}.exs` (repo config, `ecto_repos`), `.env`/`.env.test` (`SIGNALING_SERVER_ADMIN_DATABASE_PATH`), `test/support/data_case.ex`, `test/test_helper.exs` (sandbox wiring).
- **New dependency surface**: none — reuses existing Ecto/SQLite/LiveView stack.
- **Environment**: new required env var `SIGNALING_SERVER_ADMIN_DATABASE_PATH` wherever the app runs.
- **Session interaction**: portal auth uses a distinct session key (`:signaling_server_admin_token`); as with the stream-server portal, sign-in/sign-out clears the whole session cookie, so concurrent sign-in with other portals in one browser is not supported.
