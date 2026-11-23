# Proposal

## Why

The main admin portal's "Stream servers" scope (directory of stream servers plus
their per-server public/private signing keys, stored in the main application
database) has been superseded by the dedicated Stream Server Admin Portal
(`stream_server_admin_portal`), which now manages the same domain with its own
database, API, and richer lifecycle. The old scope is dead weight: duplicated UI,
routes, schemas, and two tables in the main database that nothing else uses.

## What Changes

- Remove the `VideoConference.AdminPortal.StreamServers` context and the
  `stream_servers/` directory: `StreamServer`, `PublicStreamServerKey`, and
  `KeyEncryption` modules. **BREAKING**
- Move `KeyEncryption` under the `AdminPortal.StreamService` namespace — the
  Stream Service scope still encrypts `aak_` API key secrets with it and is
  unaffected otherwise.
- Remove the admin portal LiveViews `StreamServersLive` and
  `PublicStreamServerKeysLive` together with their `/admin/stream-servers*`
  routes (and the `/admin`-prefixed mirror routes). **BREAKING**: the
  `/admin/stream-servers`, `/admin/stream-servers/new`,
  `/admin/stream-servers/:id/edit`, `/admin/stream-servers/keys`,
  `/admin/stream-servers/keys/new`, `/admin/stream-servers/keys/generate`, and
  `/admin/stream-servers/keys/:id/edit` pages disappear.
- Remove the "Stream servers" sidebar item (with its "Public keys" sub-item)
  from the admin portal navigation.
- Drop the `stream_servers` and `public_stream_server_keys` tables from the main
  application database via a new migration. **BREAKING**: any existing rows in
  these tables are destroyed.
- Remove the obsolete tests and fixtures (`stream_servers_test.exs`,
  `key_encryption_test.exs`, `public_stream_server_keys_test.exs`, both
  LiveView tests, and the `stream_servers` / `public_stream_server_keys`
  fixtures).

## Capabilities

### New Capabilities

_None._

### Modified Capabilities

- `admin-portal`: the "Admin navigation" requirement drops the "Stream servers"
  sidebar item and its "Public keys" sub-item.
- `stream-servers`: every requirement is removed — the capability is deleted in
  full (the admin portal stream server directory no longer exists).
- `stream-server-public-keys`: every requirement is removed — the capability is
  deleted in full (admin-managed per-stream-server signing keys no longer
  exist).

## Impact

- **Code**: `lib/video_conference/admin_portal/stream_servers*` (deleted),
  `lib/video_conference/admin_portal/stream_service*` (alias updated to the
  relocated `KeyEncryption`),
  `lib/video_conference_web/admin_portal/live/{stream_servers_live,public_stream_server_keys_live}.ex`
  (deleted), `lib/video_conference_web/admin_portal/router.ex` (routes removed),
  `lib/video_conference_web/admin_portal/admin_components.ex` (sidebar links
  removed).
- **Database**: new migration in `priv/repo/migrations` drops
  `stream_servers` and `public_stream_server_keys`. Historical create
  migrations are left untouched.
- **Config**: the `:stream_server_keys, :encryption_secret` app-env setting
  (`SECRET_KEY_TO_ENCRYPT_PRIVATE_KEY`) stays — it is still used by Stream
  Service API key encryption.
- **Unaffected**: `VideoConference.StreamServerAdminPortal` (its own repo,
  router, and LiveViews stay), `VideoConference.StreamServers.Countries`
  (still used by the stream server admin portal), the `known_hosts` and
  `stream_service` admin portal scopes, and the `portal-public-stream-server-keys`,
  `stream-server-directory`, and `stream-service` capabilities.
