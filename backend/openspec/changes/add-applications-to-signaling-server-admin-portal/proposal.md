# Proposal

## Why

The signaling server admin portal currently has no domain entities —
only admin authentication and the event-store infrastructure. Third-party
applications that will interact with the signaling server need a
management home, mirroring the applications feature that already exists
in the stream server admin portal, but scoped to the applications page
only.

## What Changes

- Add an `applications` table to the signaling server portal database
  (UUID id, name, description, enabled, `channel_name`, `lock_version`,
  timestamps) via a portal-repo migration.
- Add `SignalingServerAdminPortal.Applications` context and `Application`
  schema — a trimmed port of `StreamServerAdminPortal.Applications`:
  list, get, create, rename, edit description, enable/disable. No API
  keys, no public keys, no stream-server assignment, no delete.
- Each application carries a required, immutable `channel_name` chosen at
  creation from a constant list (`shared_link_conference`, `phone_call`)
  — the signaling server's channel topic prefixes — rendered with
  human-friendly labels via the shared `DropdownComponent`.
- Append domain events (`ApplicationAdded` carrying `channel_name`,
  `ApplicationRenamed`, `ApplicationDescriptionUpdated`,
  `ApplicationEnabled`, `ApplicationDisabled`) to the signaling
  portal's own event store in the same transaction as each mutation.
- Add `ApplicationsLive` (index + new + rename/description modals +
  enabled toggle) at `/signaling-server-admin/applications`, with the
  required `/signaling-server-admin`-prefixed mirror routes, and an
  "Applications" link in the portal sidebar under Dashboard.

Deliberately out of scope: API keys, public keys, any `/api` surface,
seeded/default applications, `channel_name` editing, application
deletion.

## Capabilities

### New Capabilities

- `signaling-server-applications`: Management of third-party applications
  in the signaling server admin portal — application records with a
  constant-list `channel_name`, the applications management page, and
  application lifecycle events in the portal event store.

### Modified Capabilities

- `signaling-server-admin-portal`: The "Portal navigation" requirement
  gains an "Applications" sidebar link.

## Impact

- New context/schema/events under
  `lib/video_conference/signaling_server_admin_portal/applications*`.
- New LiveView
  `lib/video_conference_web/signaling_server_admin_portal/live/applications_live.ex`.
- New migration in `priv/signaling_server_admin_portal_repo/migrations`.
- Edits to the signaling portal router (live + mirror routes) and
  `admin_components.ex` sidebar.
- No changes to the stream server admin portal, the main app database,
  or any public API.
