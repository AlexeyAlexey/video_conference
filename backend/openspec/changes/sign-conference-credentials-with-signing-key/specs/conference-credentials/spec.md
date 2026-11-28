# Spec Delta

## ADDED Requirements

### Requirement: Tokens signed with the self app's signing key

Each `auth_token` in conference credentials SHALL be a JWT signed with
the self stream service app's first enabled published signing key
(`key_id` present, ordered by `inserted_at`): the JWT `kid` header SHALL
be `<application_id>/<key_id>` — the self app's `id` followed by the
signing key's `key_id` — and the key's `algorithm` SHALL be the JWT
`alg`.

#### Scenario: Kid header identifies the app and signing key

- **WHEN** credentials are issued and the self app's enabled published
  signing key has `key_id` `k1`
- **THEN** each stream type's `auth_token` carries `kid`
  `<application_id>/k1` in its JWT header

#### Scenario: Algorithm taken from the signing key

- **WHEN** the self app's enabled published signing key uses `ES256`
- **THEN** each `auth_token` is signed with `alg` `ES256` and verifies
  against that key's public half

#### Scenario: First enabled published key by insertion order

- **WHEN** the self app has several enabled published signing keys
- **THEN** tokens are signed with the one having the earliest
  `inserted_at`

### Requirement: Missing signing key fails credential issuance

When the self app has no enabled published signing key or its stored
private key cannot be decrypted, the credentials request SHALL fail as
503 — the same surface as a missing self credential. No credentials
are issued.

#### Scenario: Self app without an enabled published signing key

- **WHEN** a participant requests credentials and the self app has no
  enabled signing key with a `key_id`
- **THEN** the conference credentials request is rejected with 503

#### Scenario: Signing private key fails to decrypt

- **WHEN** the enabled signing key's stored `private_key` cannot be
  decrypted
- **THEN** the conference credentials request is rejected with 503
