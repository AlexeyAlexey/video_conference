# Spec Delta

## REMOVED Requirements

### Requirement: Portal stream server public key record

**Reason**: Per-application stream server public keys exist only so
stream servers could verify app-signed join JWTs. Join tokens are now
signed by the portal's own signing keys (`stream-server-signing-keys`),
so the record type is deleted and its table dropped.
**Migration**: None — no replacement record; the portal `signing_keys`
records serve JWT verification via `GET /api/stream-server/public-key`.

### Requirement: Optimistic concurrency for portal stream server public keys

**Reason**: The record type is deleted.
**Migration**: None.

### Requirement: Event emitted on stream server public key creation

**Reason**: The record type and the `StreamServerPublicKeyWasAdded`
event type are deleted together.
**Migration**: None — historical event rows remain in the append-only
store; no new events of this type are emitted.

### Requirement: Portal stream server public keys page and required application selection

**Reason**: The `/stream-server-admin/applications/stream-server-public-keys`
page is deleted — there are no per-application public keys to manage.
**Migration**: None — portal admins manage JWT signing keys under
`/stream-server-admin/signing-keys` instead.

### Requirement: Portal stream server public key management

**Reason**: The page and record type are deleted.
**Migration**: None.

### Requirement: Responsive stream server public keys UI

**Reason**: The page is deleted.
**Migration**: None.

### Requirement: Stream server public key mutation events

**Reason**: The record type and the
`StreamServerPublicKeyWasEnabled/Disabled/Removed` event types are
deleted together.
**Migration**: None — historical event rows remain; no new events of
these types are emitted.

### Requirement: Stream server public key events carry the persisted lock_version

**Reason**: The event types are deleted.
**Migration**: None.

### Requirement: Soft-deleted stream server public keys are hidden

**Reason**: The record type is deleted.
**Migration**: None.

### Requirement: Stream server public key creation is idempotent by external_id

**Reason**: The record type is deleted; `external_id` deduplication no
longer applies.
**Migration**: None.
