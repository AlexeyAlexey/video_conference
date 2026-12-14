# Tasks

## 1. Signaling servers list row actions menu

- [x] 1.1 In `lib/video_conference_web/signaling_server_admin_portal/live/signaling_servers_live.ex`, replace the bare "Assign" link in each row's actions cell with the popover + anchor-positioned three-dot menu (same pattern as `StreamServerPublicKeysLive`): a `popovertarget` button with `hero-ellipsis-vertical` icon and `anchor-name` style, and a `<ul popover>` with `position-anchor` + `position-try-fallbacks: flip-block`. Menu items are `<button>`s with `popovertarget`/`popovertargetaction="hide"` (a `patch` keeps the `<ul>` in the DOM, so the popover must be hidden explicitly): "Assign applications" uses `phx-click={JS.patch("/signaling-server-admin/signaling-servers/#{server.id}/assign" <> filter_query(@application_filter))}` and keeps the existing `assign-signaling-server-#{server.id}` id; "API Keys" uses `phx-click={JS.navigate("/signaling-server-admin/signaling-servers/api-keys?signaling_server_id=#{server.id}")}` with id `api-keys-signaling-server-#{server.id}`. Verify `mix compile` succeeds and the list renders the menu per row.
- [x] 1.2 Update `test/video_conference_web/signaling_server_admin_portal/live/signaling_servers_live_test.exs`: assert each row exposes the actions menu (e.g. `server-actions-menu-#{server.id}`), keep the existing `assign-signaling-server-#{id}` assertions working through the menu item, and assert the API Keys item navigates to `/signaling-server-admin/signaling-servers/api-keys?signaling_server_id=<id>` (via `assert_patch`/`assert_redirect` or rendered href). Verify `dotenv -e .env.test mix test test/video_conference_web/signaling_server_admin_portal/live/signaling_servers_live_test.exs` passes.

## 2. Stream servers list row actions menu

- [x] 2.1 Apply the identical menu to `lib/video_conference_web/stream_server_admin_portal/live/stream_servers_live.ex`: "Assign applications" patches `/stream-server-admin/stream-servers/#{server.id}/assign` keeping id `assign-stream-server-#{server.id}`; "API Keys" navigates to `/stream-server-admin/stream-servers/api-keys?stream_server_id=#{server.id}` with id `api-keys-stream-server-#{server.id}`. Verify `mix compile` succeeds and the list renders the menu per row.
- [x] 2.2 Update `test/video_conference_web/stream_server_admin_portal/live/stream_servers_live_test.exs` with the mirrored assertions. Verify `dotenv -e .env.test mix test test/video_conference_web/stream_server_admin_portal/live/stream_servers_live_test.exs` passes.

## 3. Integration check

- [x] 3.1 Run `dotenv -e .env.test mix precommit` and verify compilation, formatting, and the full test suite pass.
