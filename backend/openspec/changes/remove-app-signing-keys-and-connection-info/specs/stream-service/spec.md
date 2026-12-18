# Spec Delta

## ADDED Requirements

### Requirement: Optimistic concurrency for apps and API keys

Every update or delete of a stream service app or API key SHALL be
guarded by the record's `lock_version`: the write succeeds only when
the persisted `lock_version` still matches the loaded version, and a
successful write increments it. A stale write SHALL fail and report
the record as stale through the normal error channel — it SHALL NOT
raise an unhandled exception.

#### Scenario: Stale edit fails

- **WHEN** two admins load the same app and both submit a rename, the
  second writer's persisted `lock_version` no longer matching
- **THEN** the second write fails with a `lock_version` error and the
  first write's value stands

### Requirement: API key deletion wipes the secret

Deleting an API key SHALL additionally set its `api_key` to NULL in
the same write, so a deleted record carries no usable secret.

#### Scenario: Secret wiped on delete

- **WHEN** an admin deletes an API key
- **THEN** the soft-deleted row has `deleted_at` set and `api_key` NULL

### Requirement: Remote stream service API client

The system SHALL provide a REST API client that calls the remote
stream service API using an app's `host` as base URL and a key's
decrypted secret sent as the `X-API-Key` header, exposing the remote
`connection-credentials` endpoint and returning response bodies on
success and the HTTP status with error body on failure.

#### Scenario: Issuing connection credentials

- **WHEN** the client requests connection credentials for an app whose
  host is `https://stream.example.com` with keys entries and a
  `participant_id`
- **THEN** it issues `POST
  https://stream.example.com/stream-server-admin/api/application/connection-credentials`
  with the `X-API-Key` header and a JSON body carrying `keys` and
  `participant_id`, and returns the JSON array

#### Scenario: Remote rejects the credential

- **WHEN** the remote service responds 401
- **THEN** the client returns an error carrying the 401 status and the
  remote error body, without raising

### Requirement: API key soft delete

Deleting an API key SHALL set its `deleted_at` timestamp instead of
removing the row. Deleted keys SHALL be excluded from all list and get
operations and SHALL NOT appear anywhere in the portal UI. Apps have
no delete operation.

#### Scenario: Deleted API key disappears

- **WHEN** an admin deletes an API key
- **THEN** it no longer appears in the API keys list or any get-by-id
  lookup

## REMOVED Requirements

### Requirement: Stream service signing key records

**Reason**: Apps no longer sign join tokens — the stream server admin
portal's own signing keys sign them via `connection-credentials` — so
the local JWT key-pair registry is obsolete. The schema, its UI, and
the `stream_service_signing_keys` table are deleted.
**Migration**: The table is dropped by migration; any stored key
material is discarded with it. No replacement — token signing moved to
the portal entirely.

### Requirement: Enabling a signing key requires a key id

**Reason**: Signing keys are deleted; the `key_id`/`kid` linkage rule
no longer applies.
**Migration**: None — the join JWT `kid` now points at portal signing
key records.

### Requirement: Signing private keys stored encrypted and hidden

**Reason**: Signing keys are deleted; there is no private key material
to protect.
**Migration**: None — stored ciphertext is destroyed with the dropped
table.

### Requirement: Signing key creation by paste or generation

**Reason**: Signing keys are deleted.
**Migration**: None.

### Requirement: Signing keys page and required app filter

**Reason**: The `/admin/stream-service/apps/signing-keys` page is
deleted — apps have no signing keys to manage.
**Migration**: None — portal-side JWT signing keys are managed under
`/stream-server-admin/signing-keys` (portal admin UI).

### Requirement: Signing key management

**Reason**: Signing keys and their page are deleted.
**Migration**: None.

### Requirement: Publishing a signing key

**Reason**: The remote `public-keys/add` endpoint is deleted along
with the publish flow — there is nothing to publish to.
**Migration**: None — join tokens are issued by `connection-credentials`
and signed with portal keys.

### Requirement: Remote-synchronized mutations on published keys

**Reason**: The remote public-key endpoints and local signing keys are
both deleted; there is no remote state to sync.
**Migration**: None.

### Requirement: A published key's key id cannot be changed

**Reason**: Signing keys are deleted; `key_id` immutability no longer
applies.
**Migration**: None.

### Requirement: A key id is unique per app

**Reason**: Signing keys are deleted; the partial unique index is
dropped with the table.
**Migration**: None.

### Requirement: Self app signing parameters resolution

**Reason**: Local JWT signing parameters are no longer needed — tokens
are minted remotely by `connection-credentials`, which returns a
ready `token`/`uri`. The operation was already unused.
**Migration**: None — credential resolution uses the self app's
`self` credential (`Self app credential resolution`) to call
`connection-credentials`.

### Requirement: Signing parameters resolution failures

**Reason**: Signing parameters resolution is removed.
**Migration**: None — credential failures surface from `self`
credential resolution and the remote call instead.

### Requirement: Optimistic concurrency

**Reason**: Rewritten without the signing-key scenario — the
signing-key feature is removed; the concurrency rule itself is
unchanged for apps and API keys.
**Migration**: See the ADDED requirement "Optimistic concurrency for
apps and API keys".

### Requirement: Key deletion wipes the secret

**Reason**: Rewritten without the signing-key clause and scenario —
signing keys are removed.
**Migration**: See the ADDED requirement "API key deletion wipes the
secret".

### Requirement: Remote API client scope

**Reason**: Rewritten to expose only `connection-credentials` — the
`connection-info`, `available-countries`, and `public-keys` client
functions are removed with the features they served.
**Migration**: See the ADDED requirement "Remote stream service API
client".

### Requirement: Responsive stream service UI

**Reason**: The signing-keys page is removed; the surviving apps and
API keys pages remain covered by the admin portal's responsive-UI
requirement (`admin-portal` — "Responsive admin UI").
**Migration**: None — no stream-service-specific responsive
requirement is kept.

### Requirement: Key soft delete

**Reason**: Rewritten without the signing-key clause and scenario —
signing keys are removed.
**Migration**: See the ADDED requirement "API key soft delete".
