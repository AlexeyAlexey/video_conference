# Tasks

## 1. App registry (migration, schema, context)

- [x] 1.1 Create migration `create_signaling_service_apps`: `:string` primary key, `name` null false, `description`, `host` null false, `channel_name` null false, `self`/`enabled` default false, `lock_version` default 1, timestamps; partial unique index on `channel_name` `WHERE self` (e.g. `signaling_service_apps_self_channel_index`). Verify `mix ecto.migrate` applies cleanly on dev and test databases
- [x] 1.2 Create `SignalingServiceApp` schema (`lib/video_conference/admin_portal/signaling_services/signaling_service_app.ex`): `autogenerate: false` id, `channel_names/0` returning `~w(shared_link_conference phone_call)`, create changeset (id/name/host/channel_name required, id uniqueness, full-URL host, inclusion), `name`/`description`/`host`/`enabled`/`self` changesets with `optimistic_lock`, and a `unique_self` check + unique constraint scoped to the app's `channel_name`. Verify schema tests pass
- [x] 1.3 Create `SignalingServices` context (`lib/video_conference/admin_portal/signaling_services.ex`): `list_apps/1`, `get_app!/1`, `create_app/1`, `rename_app/2`, `edit_app_description/2`, `edit_app_host/2`, `mark_app_self/1`, `unmark_app_self/1`, `enable_app/1`, `disable_app/1`, `change_app/2`, `channel_names/0`. Add `signaling_services_fixtures.ex`. Verify `test/lib/video_conference/admin_portal/signaling_services_test.exs` covers: created disabled, channel immutability, one self per channel (second mark on same channel fails on `self`, different channel succeeds), stale `lock_version` failure

## 2. Apps page

- [x] 2.1 Create `SignalingServicesHelpers` (`lib/video_conference_web/admin_portal/signaling_services_helpers.ex`): `channel_name_options/0` and `channel_name_label/1` returning "Shared link conference" / "Phone call". Verify helper tests pass
- [x] 2.2 Create `VideoConferenceWeb.AdminPortal.SignalingServices.AppsLive` (`lib/video_conference_web/admin_portal/live/signaling_services/apps_live.ex`) cloning `StreamServiceAppsLive`'s modal flow: app table with a Channel column and 50-char click-to-expand descriptions, add modal with `DropdownComponent` channel picker (`handle_info({:channel_name_picked, _})` → `put_change`), rename/edit-description/edit-host modals, mark/unmark self, enabled toggle. Verify `stream_service_apps_live_test.exs`-mirrored tests (in `signaling_services_apps_live_test.exs`) pass, plus: channel options render labels, channel shows label in the list, no edit path changes `channel_name`, second self mark on the same channel flashes the per-channel error

## 3. Routing and sidebar

- [x] 3.1 Add `live "/signaling-service/apps", SignalingServices.AppsLive, :index` to the admin router's live_session plus the `/admin/signaling-service/apps` mirror route for LiveView `route_info` resolution. Verify the page mounts at `/admin/signaling-service/apps` without a reload loop
- [x] 3.2 Add the "Signaling Service" sidebar group with an "Apps" sub-item linking to `/admin/signaling-service/apps` in `admin_components.ex`. Verify the sidebar renders the group for an authenticated admin

## 4. Verification

- [x] 4.1 Run `dotenv -e .env.test mix precommit` and fix any pending issues — compile warnings, formatting, and the full test suite clean
