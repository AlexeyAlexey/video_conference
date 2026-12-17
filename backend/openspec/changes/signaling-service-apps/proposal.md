# Proposal

## Why

The signaling server admin portal manages applications bound to
signaling channels (`shared_link_conference`, `phone_call`) and issues
connection credentials to them over its application API. The main app
must act as one of those registered applications, so the admin portal
needs a local registry of remote signaling service applications —
mirroring the existing stream service registry — before any credential
calls can be wired up.

## What Changes

- New `VideoConference.AdminPortal.SignalingServices` context with a
  `SignalingServiceApp` schema (`signaling_service_apps` table):
  admin-entered unique string `id`, non-unique `name`, optional
  `description`, `host` base URL, `channel_name`, `self` and `enabled`
  flags, `lock_version`, timestamps.
- `channel_name` is chosen at creation from the fixed list
  `shared_link_conference` / `phone_call` and is immutable afterwards.
- `self` marks this deployment's app per channel: at most one self app
  per `channel_name` (partial unique index), so the deployment can be
  self on both channels at once via two app records.
- Apps are created disabled, are never deleted, and every write is
  guarded by `lock_version` optimistic locking.
- New admin portal page `/admin/signaling-service/apps` (LiveView)
  listing apps with per-field edit modals (rename, description, host),
  mark/unmark self, and an enabled toggle — same interaction model as
  Stream Service Apps. Channel picker uses `DropdownComponent`;
  descriptions longer than 50 characters truncate with click-to-expand.
- New "Signaling Service" group with an "Apps" sub-item in the admin
  portal sidebar.

API keys, signing keys, and a remote API client scope are explicitly
out of scope for this change — the registry lands first.

## Capabilities

### New Capabilities

- `signaling-service`: Keeps a local registry in the admin portal of
  remote signaling service applications — their ids, hosts, channel
  bindings, and self/enabled state — so the main app can later act as a
  registered signaling application. Covers the app record, per-channel
  self uniqueness, optimistic concurrency, and the apps management page.

### Modified Capabilities

- `admin-portal`: The "Admin navigation" requirement gains a "Signaling
  Service" item with an "Apps" sub-item in the sidebar.

## Impact

- New files: `lib/video_conference/admin_portal/signaling_services.ex`,
  `lib/video_conference/admin_portal/signaling_services/signaling_service_app.ex`,
  `lib/video_conference_web/admin_portal/live/signaling_services/apps_live.ex`,
  `lib/video_conference_web/admin_portal/signaling_services_helpers.ex`,
  one migration in `priv/repo/migrations`.
- Edited files: `lib/video_conference_web/admin_portal/router.ex`
  (live route + `/admin`-prefixed mirror route),
  `lib/video_conference_web/admin_portal/admin_components.ex`
  (sidebar group).
- No changes to the signaling server admin portal, the remote API, or
  existing credential flows.
