# Spec Delta

## REMOVED Requirements

### Requirement: Public stream server key record

**Reason**: The main admin portal's stream server scope — including its
per-server signing key records in the main database — is removed.
**Migration**: The `public_stream_server_keys` table is dropped by a new
migration; public keys are managed in the stream server admin portal
(`portal-public-stream-server-keys`).

### Requirement: Private key encrypted at rest

**Reason**: The admin-managed signing keys this requirement protected are
removed; `SECRET_KEY_TO_ENCRYPT_PRIVATE_KEY` continues to protect Stream
Service API key secrets under the `stream-service` capability.
**Migration**: None — records are dropped with the table.

### Requirement: Key pair generation

**Reason**: The `/admin/stream-servers/keys/generate` flow is removed with the
scope.
**Migration**: Generate/manage keys in the stream server admin portal.

### Requirement: Public keys admin list

**Reason**: The `/admin/stream-servers/keys` page is removed together with its
routes and LiveView.
**Migration**: Use the stream server admin portal's public keys page.

### Requirement: Public keys admin management

**Reason**: Admin add/edit/remove of public stream server keys in the main
admin portal is removed.
**Migration**: Manage public keys in the stream server admin portal.

### Requirement: Private key secrecy in forms

**Reason**: The forms this requirement governed are removed.
**Migration**: None — no admin portal form renders private key material after
the scope is removed.

### Requirement: Sidebar navigation sub-item

**Reason**: The "Public keys" sub-item is removed with its parent "Stream
servers" sidebar item.
**Migration**: None — the sidebar renders without the item.

### Requirement: Responsive public keys page

**Reason**: The page this requirement covered is removed.
**Migration**: None — remaining admin portal pages keep their own responsive
behavior under the `admin-portal` capability.
