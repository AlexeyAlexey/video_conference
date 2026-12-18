# Spec Delta

## ADDED Requirements

### Requirement: Public key resolution by key id

Given a `public_key_id` param, the endpoint SHALL return the stored
public key material for the enabled, non-deleted signing key record
whose id equals `public_key_id`, as a JSON body containing
`public_key_id`, `key`, and `algorithm` — the algorithm tells the
stream server which JWT `alg` the key enforces. A missing or malformed
`public_key_id` SHALL be rejected with 400.

#### Scenario: Key returned

- **WHEN** an authenticated stream server requests an enabled,
  non-deleted signing key by its record id
- **THEN** the response is 200 with `public_key_id`, the stored `key`
  material, and the key's `algorithm`

#### Scenario: Malformed param rejected

- **WHEN** `public_key_id` is missing or not a UUID
- **THEN** the response is 400

### Requirement: Key not-found semantics

The endpoint SHALL respond 404 when the requested key does not exist,
is disabled, or is soft-deleted. Disabled and deleted keys SHALL be
indistinguishable from missing ones.

#### Scenario: Unknown key id

- **WHEN** an authenticated request names a `public_key_id` that does
  not exist
- **THEN** the response is 404

#### Scenario: Disabled or deleted key

- **WHEN** an authenticated request names a disabled or soft-deleted
  key
- **THEN** the response is 404

## REMOVED Requirements

### Requirement: Public key resolution by application and key id

**Reason**: Join tokens are now portal-signed, carrying the signing
key's record id as the JWT `kid`; per-application public key records
are no longer the resolution source.

**Migration**: Callers pass only `public_key_id` (the JWT `kid`) and
read a response body without `application_id`.

### Requirement: Assignment-scoped authorization

**Reason**: Signing keys are portal-global and carry no application
ownership, so there is no application scope left to authorize against.

**Migration**: Any enabled `ssak_` credential can fetch any key's
public half; no application assignment is required.

### Requirement: Not-found semantics

**Reason**: The application-scoped not-found conditions no longer
exist — there is no `application_id` param and no per-application key
ownership to check.

**Migration**: Replaced by the key not-found semantics requirement —
404 when the key is missing, disabled, or soft-deleted.
