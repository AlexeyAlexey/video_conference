# Spec Delta

## ADDED Requirements

### Requirement: Public key endpoint accepts signaling server credentials only

The public key endpoint SHALL accept only `sigak_` credentials. A request
authenticated with an `saak_` credential SHALL be rejected with 401, even
when the credential itself is valid and enabled.

#### Scenario: Application credential rejected

- **WHEN** a request to the public key endpoint presents a valid enabled
  `saak_` secret
- **THEN** the request is rejected with 401

### Requirement: Public key resolution by key id

Given a `public_key_id` param, the endpoint SHALL return the stored
public key material for the enabled, non-deleted signing key record
whose id equals `public_key_id`, as a JSON body containing
`public_key_id`, `key`, and `algorithm` — the algorithm tells the
signaling server which JWT `alg` the key enforces. A missing or malformed
`public_key_id` SHALL be rejected with 400.

#### Scenario: Key returned

- **WHEN** an authenticated signaling server requests an enabled,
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
