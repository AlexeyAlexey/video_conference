# Spec Delta

## REMOVED Requirements

### Requirement: Stream server record

**Reason**: The main admin portal's stream server directory is superseded by
the dedicated Stream Server Admin Portal and is being removed entirely.
**Migration**: The `stream_servers` table is dropped by a new migration; any
records must be re-created in the stream server admin portal if still needed.

### Requirement: Stream server country location

**Reason**: The main admin portal's stream server directory is removed;
country selection for stream servers continues to exist in the stream server
admin portal.
**Migration**: None — the `stream_servers` table (including `country`) is
dropped.

### Requirement: Certificate hash in settings

**Reason**: The main admin portal's stream server directory is removed;
certificate hashes are managed in the stream server admin portal.
**Migration**: None — the `stream_servers` table (including `settings`) is
dropped.

### Requirement: Stream servers admin list

**Reason**: The `/admin/stream-servers` page is removed together with its
routes and LiveView.
**Migration**: Use the stream server admin portal's stream servers page.

### Requirement: Stream servers admin management

**Reason**: Admin add/edit/remove of stream servers in the main admin portal
is removed.
**Migration**: Manage stream servers in the stream server admin portal.

### Requirement: Sidebar navigation entry

**Reason**: The "Stream servers" sidebar item is removed because the pages it
linked to no longer exist.
**Migration**: None — the sidebar renders without the item.

### Requirement: Responsive admin pages

**Reason**: The admin pages this requirement covered are removed.
**Migration**: None — remaining admin portal pages keep their own responsive
behavior under the `admin-portal` capability.
