# Spec Delta

## ADDED Requirements

### Requirement: Self app signing parameters resolution

The system SHALL resolve JWT signing parameters for the enabled app
marked `self`: the app's `id` (`application_id`) and the first enabled,
published (`key_id` present), non-deleted signing key ordered by
`inserted_at`, returning its `key_id`, `algorithm`, and decrypted
`private_key`.

#### Scenario: First enabled published key returned

- **WHEN** the self app has enabled published signing keys
- **THEN** the parameters carry the app's `id` (`application_id`) and
  the `key_id`, `algorithm`, and decrypted `private_key` of the enabled
  published key with the earliest `inserted_at`

#### Scenario: Disabled, unpublished, and deleted keys skipped

- **WHEN** the earliest-inserted signing key is disabled, unpublished
  (no `key_id`), or deleted and a later key is enabled and published
- **THEN** the parameters come from the later enabled published key

### Requirement: Signing parameters resolution failures

Resolution SHALL fail when no enabled app is marked `self`, when the
self app has no enabled published signing key, or when the stored
`private_key` fails to decrypt.

#### Scenario: No self app

- **WHEN** no enabled stream service app is marked `self`
- **THEN** signing parameters resolution fails

#### Scenario: No enabled published signing key

- **WHEN** the self app has no enabled signing key with a `key_id`
- **THEN** signing parameters resolution fails

#### Scenario: Undecryptable private key

- **WHEN** the enabled signing key's stored `private_key` ciphertext
  cannot be decrypted
- **THEN** signing parameters resolution fails
