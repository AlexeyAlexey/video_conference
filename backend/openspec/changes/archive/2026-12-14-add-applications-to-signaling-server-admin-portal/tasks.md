# Tasks

## 1. Schema and migration

- [x] 1.1 Create `priv/signaling_server_admin_portal_repo/migrations/<ts>_create_applications.exs` creating `applications` (binary_id pk, `name` not null, `description` text, `enabled` bool default true not null, `channel_name` not null, `lock_version` int default 1 not null, timestamps) with no unique index on `name`; verify `dotenv -e .env.test mix test` runs the migration cleanly on the portal repo
- [x] 1.2 Create `SignalingServerAdminPortal.Applications.Application` schema (`lib/video_conference/signaling_server_admin_portal/applications/application.ex`) with `channel_names/0` and `changeset` — `channel_name_options/0` ([{"Shared link conference", "shared_link_conference"}, {"Phone call", "phone_call"}]) and `channel_name_label/1` live in the web-layer `VideoConferenceWeb.SignalingServerAdminPortal.ApplicationHelpers` — `changeset` (create: casts name/description/enabled/channel_name, validates name + channel_name required, channel_name inclusion), `name_changeset`, `description_changeset`, `enabled_changeset` (all with `optimistic_lock`, none casting `channel_name`); verify `mix compile` succeeds

## 2. Context, events, and fixtures

- [x] 2.1 Create event modules under `lib/video_conference/signaling_server_admin_portal/applications/events/` (`ApplicationAdded` carrying `channel_name`, `ApplicationRenamed`, `ApplicationDescriptionUpdated`, `ApplicationEnabled`, `ApplicationDisabled`) each with `new/1` snapshotting the record; verify `mix compile` succeeds
- [x] 2.2 Create `SignalingServerAdminPortal.Applications` context (`applications.ex`) with `list_applications/1`, `get_application!/1`, `create_application/1`, `rename_application/2`, `edit_application_description/2`, `enable_application/1`, `disable_application/1`, `change_application/2`, each mutation wrapped in `Ecto.Multi` + `EventStore.append`; verify `mix compile` succeeds
- [x] 2.3 Add an `application_fixture` helper to `test/support/fixtures/signaling_server_admin_portal_fixtures.exs` and create `test/lib/video_conference/signaling_server_admin_portal/applications_test.exs` covering create (incl. channel_name required/inclusion/label), rename, description edit, enable/disable, stale `lock_version`, and each stored event's type + `lock_version`; verify `dotenv -e .env.test mix test test/lib/video_conference/signaling_server_admin_portal/applications_test.exs` passes

## 3. Applications page, routes, and sidebar

- [x] 3.1 Create `VideoConferenceWeb.SignalingServerAdminPortal.ApplicationsLive` porting the stream-server page: index table (App ID + copy, Name + rename, Channel label, Description + edit, Enabled toggle), `:new` inline form with `DropdownComponent` channel picker (`ApplicationHelpers.channel_name_options/0`), rename/description modals, pushing patches to `/signaling-server-admin/applications`; verify `mix compile` succeeds
- [x] 3.2 Add `live "/applications"` (`:index`) and `live "/applications/new"` (`:new`) plus the `/signaling-server-admin`-prefixed mirror pair to the `:signaling_server_admin` live_session in the portal router; verify `mix phx.routes VideoConferenceWeb.SignalingServerAdminPortal.Router` lists them
- [x] 3.3 Add the "Applications" sidebar link (`hero-squares-2x2`, navigate to `/signaling-server-admin/applications`) under Dashboard in `SignalingServerAdminPortal.AdminComponents.admin_sidebar`; verify `mix compile` succeeds
- [x] 3.4 Create `test/video_conference_web/signaling_server_admin_portal/live/applications_live_test.exs` covering page auth, list rendering with channel labels, create via the dropdown form, rename/description modals, enabled toggle, and the sidebar link; verify `dotenv -e .env.test mix test test/video_conference_web/signaling_server_admin_portal/live/applications_live_test.exs` passes
- [x] 3.5 Add pagination: `list_applications/1` `:page`/`:per_page` opts + `count_applications/1` in the context; `?page=` param, clamping, and prev/next pager (20 rows/page) in `ApplicationsLive`; context and LiveView tests pass

## 4. Verification

- [x] 4.1 Run `dotenv -e .env.test mix precommit` and fix any pending issues
- [x] 4.2 Boot `dotenv -e .env mix phx.server`, sign in at `/signaling-server-admin/log-in`, and verify the Applications page end-to-end: sidebar link renders, create an application per channel via the dropdown, rename, edit description, toggle enabled

## Workflow follow-up

- Archive the change after the project's review requirements are satisfied (`/openspec-archive-change`).
