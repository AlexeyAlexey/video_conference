# Design

## Context

The stream-server admin portal (`VideoConference.StreamServerAdminPortal` + `VideoConferenceWeb.StreamServerAdminPortal`) already implements exactly the auth slice this change needs: a dedicated SQLite Repo (`priv/stream_server_admin_portal_repo`), email/password `Accounts` context (`Admin`/`Token`/`Scope`), `AdminAuth` plugs and `on_mount` hooks, a controller-rendered log-in, LiveView dashboard/settings inside a `live_session`, a collapsible sidebar, and a `forward "/stream-server-admin"` mount with `/stream-server-admin`-prefixed mirror `live` routes for LiveView `route_info` resolution. This change ports that structure — auth parts only — to a third portal. See proposal.md for motivation and scope.

## Goals / Non-Goals

**Goals:**

- A `/signaling-server-admin` portal with its own router, database, session key, and namespace, structurally identical to the stream-server portal so future signaling-server management features drop in without restructuring.
- Email/password sign-in, sign-out, and password change only; dashboard + settings as the LiveView shell.
- Full sidebar/collapse mechanics from the stream-server portal, with a stub navigation (dashboard, settings, admin email, log out).

**Non-Goals:**

- No signaling server records, API keys (`ApiKeyAuth`, `ssak_`/`aak_`), applications, key management, event store, or portal JSON API.
- No change to signaling runtime behavior: `SIGNALING_SERVER_URL` / `SIGNALING_SERVER_PRIVATE_KEY` env config and join-JWT minting stay as they are.

## Decisions

- **Namespace mirrors the existing portal one level down.** `VideoConference.SignalingServerAdminPortal` (context: `Repo`, `Accounts`, `Accounts.{Admin,Token,Scope}`) and `VideoConferenceWeb.SignalingServerAdminPortal` (web: `Router`, `AdminAuth`, `AdminComponents`, `SessionController`, `SessionHTML`, `DashboardLive`, `SettingsLive`). Alternative — nesting under the existing `Signaling` context — rejected: the portal is a self-contained admin surface with its own Repo, exactly like the stream-server portal.
- **Dedicated third Repo.** `VideoConference.SignalingServerAdminPortal.Repo` with `priv: "priv/signaling_server_admin_portal_repo"`, added to `ecto_repos`, the supervision tree, and the sandbox lists in `test_helper.exs`/`data_case.ex`. Database path from a new env var `SIGNALING_SERVER_ADMIN_DATABASE_PATH` in `dev.exs`, `test.exs`, `runtime.exs`, `.env`, `.env.test` — mirroring `STREAM_SERVER_ADMIN_DATABASE_PATH`.
- **Auth is a straight port.** Session key `:signaling_server_admin_token`; `Accounts` keeps the same API (`get_admin_by_email_and_password`, `generate_session_token`, `get_admin_by_session_token`, `delete_session_token`, `change_admin_password`, `update_admin_password` with `validate_current: true` + delete-all-tokens); `AdminAuth` keeps the same plugs/hooks with redirects repointed to `/signaling-server-admin`. Default admin `admin@admin.com`/`admin` seeded by a portal migration.
- **`forward` + mirror `live` routes.** Main router gains `forward "/signaling-server-admin", VideoConferenceWeb.SignalingServerAdminPortal.Router`. The inner router keeps the same mirror-route block the stream-server portal uses (`/signaling-server-admin`, `/signaling-server-admin/settings`) solely for `Phoenix.Router.route_info` resolution during LiveView channel mounts — without them LV mounts are rejected and the page reload-loops. The `:api` pipeline and `ApiKeyAuth` are omitted: nothing consumes them yet.
- **LiveView for the authenticated shell.** Settings stays a LiveView (as in the template) rather than controller HTML — the port is then uniform and future CRUD pages land in the same `live_session` with no rework.
- **Sidebar keeps full mechanics, stub content.** `admin_sidebar` `on_mount` hook (collapsed default, drawer below `lg`, permanent at `lg+`) and the sidebar component port over unchanged; the nav itself lists only dashboard, settings, email, log out.

## Risks / Trade-offs

- **Shared session cookie clears across portals.** `log_in_admin`/`log_out_admin` call `clear_session()`, so signing in or out of the signaling portal invalidates `/admin` and `/stream-server-admin` sessions in the same browser (inherited behavior). → Accepted for parity; revisit if concurrent portal sessions become a requirement.
- **Mirror routes are easy to forget.** Every future LiveView route needs a `/signaling-server-admin`-prefixed twin or mounts reload-loop. → Mitigated by keeping the documented mirror block + its explanatory comment, and by LiveView tests that exercise the public paths.
- **Copy drift.** Two near-identical portal implementations invite divergence. → Accepted deliberately: portals are expected to evolve independently (per the stream-server portal's own rationale); shared extraction would couple them.
- **New required env var.** Deployments and test runs fail to boot without `SIGNALING_SERVER_ADMIN_DATABASE_PATH`. → Documented in proposal Impact; same operational contract as `STREAM_SERVER_ADMIN_DATABASE_PATH`.

## Migration Plan

1. Add Repo config (`config.exs` priv, `dev/test/runtime.exs` database path, `ecto_repos`), supervision child, and env vars.
2. Create portal migrations (admins + tokens tables, default-admin seed) under `priv/signaling_server_admin_portal_repo/migrations/`.
3. Port context + web modules, mount the forward, verify sign-in/sign-out/password-change flows.
4. Rollback: remove the `forward` and revert wiring; drop the portal database file. No shared schema is touched, so rollback cannot affect the main or stream-server databases.
