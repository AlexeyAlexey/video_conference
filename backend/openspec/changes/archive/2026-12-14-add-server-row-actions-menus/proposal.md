# Proposal

## Why

The per-server API keys pages (`/signaling-server-admin/signaling-servers/api-keys` and `/stream-server-admin/stream-servers/api-keys`) are only reachable through the sidebar, where the admin must then re-pick the server in a filter dropdown. A row-level actions menu on each servers list gives a direct path from a server to its API keys, and consolidates the row's actions in one place.

## What Changes

- Replace the bare "Assign" link in each row of the signaling servers list with a three-dot actions menu containing "Assign applications" (opens the existing assign view) and "API Keys" (navigates to the signaling server API keys page filtered to that server).
- Make the identical change to the stream servers list for parity: the menu's "API Keys" item navigates to the stream server API keys page filtered to that server.
- Reuse the established popover + CSS anchor-positioning menu pattern already used by the stream server public keys and stream service signing keys pages.

## Capabilities

### New Capabilities

### Modified Capabilities

- `signaling-server-directory`: each row in the signaling servers list offers an actions menu with an assign-applications item and an API-keys item that navigates to that server's API keys page.
- `stream-server-directory`: same row actions menu requirement, mirrored for stream servers.

## Impact

- `lib/video_conference_web/signaling_server_admin_portal/live/signaling_servers_live.ex`: actions column markup; "Assign" becomes a menu item.
- `lib/video_conference_web/stream_server_admin_portal/live/stream_servers_live.ex`: same markup change, mirrored.
- `test/video_conference_web/signaling_server_admin_portal/live/signaling_servers_live_test.exs` and `test/video_conference_web/stream_server_admin_portal/live/stream_servers_live_test.exs`: coverage for the menu and its navigation targets.
- No API, data model, or dependency changes.
