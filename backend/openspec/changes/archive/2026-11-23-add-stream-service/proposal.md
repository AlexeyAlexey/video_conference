# Proposal

## Why

The video conferencing backend consumes the remote stream service REST API
(implemented by `StreamServerAdminPortal`: `connection-info` and
`available-countries`, authenticated by `aak_` application API keys). The admin
portal needs a local registry of the remote applications it acts as — their ids,
hosts, and API key secrets — plus an HTTP client scope that calls the remote API
with those credentials.

## What Changes

- Add `VideoConference.AdminPortal.StreamService` context with a nested
  `StreamService.RestAPI` module (Req client, `X-API-Key` auth) that resolves
  connection info and available countries against a remote stream service.
- Add `stream_service_apps` table: custom-entry UUID id (the remote
  application's id), required unique `name`, required `host` (full base URL),
  `lock_version`, `deleted_at` (soft delete), timestamps.
- Add `stream_service_app_api_keys` table: autogen UUID id, required `name`,
  FK to `stream_service_apps`, `api_key` stored AES-256-GCM encrypted,
  `lock_version`, `deleted_at` (soft delete; delete also nulls `api_key`),
  timestamps.
- Add admin portal UI under a new "Stream Service" sidebar section:
  "Apps" (list, add, per-field rename/host edit, soft delete — cascading to
  keys) and "API Keys" (required app dropdown filter; add via paste-secret
  modal, per-field rename, soft delete with secret wipe).
- New records are never verified against the remote service — `RestAPI` is
  built in this change but has no consumer yet.

## Capabilities

### New Capabilities

- `stream-service`: Local registry in the admin portal of remote stream service
  applications (id, name, host) and their `aak_` API key secrets (encrypted,
  soft-deletable), plus the `RestAPI` client scope that calls the remote
  stream service API using an app's host and a stored key.

### Modified Capabilities

- `admin-portal`: The admin navigation/sidebar gains a "Stream Service"
  section with "Apps" and "API Keys" sub-items.

## Impact

- New context `lib/video_conference/admin_portal/stream_service.ex` with
  `stream_service/` schemas and `rest_api.ex`.
- New LiveViews under `lib/video_conference_web/admin_portal/live/`; routes
  under `/admin/stream-service/*` plus `/admin`-prefixed mirror routes.
- Sidebar update in `admin_components.ex`.
- New migrations in `priv/repo/migrations` (main DB).
- Reuses `AdminPortal.StreamServers.KeyEncryption` (AES-256-GCM) and the
  shared `DropdownComponent` for the app filter.
