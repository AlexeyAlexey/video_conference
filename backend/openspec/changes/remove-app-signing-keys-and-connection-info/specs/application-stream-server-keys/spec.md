# Spec Delta

## REMOVED Requirements

### Requirement: Key management endpoints accept application credentials only

**Reason**: Applications no longer publish stream server public keys —
the portal's own signing keys sign join tokens, so the
`public-keys` API has no consumers and is deleted.
**Migration**: None — no replacement endpoint; join tokens are issued
via `connection-credentials` and verified against portal signing keys.

### Requirement: Disabled application rejected

**Reason**: The `public-keys` endpoints are deleted; disabled
applications are still rejected during authentication on the surviving
`aak_` endpoints.
**Migration**: None — authentication behavior is unchanged on the
endpoints that remain.

### Requirement: Public key listing

**Reason**: The `public-keys` endpoints are deleted — applications have
no stream server public keys to list.
**Migration**: None.

### Requirement: Public key fetch

**Reason**: The `public-keys` endpoints are deleted — applications have
no stream server public keys to fetch.
**Migration**: None.

### Requirement: Adding a public key

**Reason**: The `public-keys` endpoints are deleted — applications no
longer register public keys because they no longer sign join tokens.
**Migration**: None — the portal signs join tokens with its own signing
keys.

### Requirement: Add is idempotent by external_id

**Reason**: The `public-keys` endpoints are deleted; `external_id`
deduplication no longer applies.
**Migration**: None.

### Requirement: Application-scoped key access

**Reason**: The `public-keys` endpoints are deleted; there are no
per-application keys to scope access to.
**Migration**: None.

### Requirement: Enable, disable, and remove mutations

**Reason**: The `public-keys` endpoints are deleted.
**Migration**: None.

### Requirement: Rename and description edits

**Reason**: The `public-keys` endpoints are deleted.
**Migration**: None.

### Requirement: Parameter validation

**Reason**: The `public-keys` endpoints are deleted.
**Migration**: None.

### Requirement: API mutations append domain events

**Reason**: The `public-keys` endpoints and the
`StreamServerPublicKeyWas*` event types are deleted together.
**Migration**: None — the removed events are no longer emitted;
historical event rows remain in the append-only store.
