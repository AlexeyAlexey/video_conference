# Signaling Server Signing Keys Specification

## Purpose

Manages portal-global JWT signing key pairs in the signaling server admin portal — the private halves used to sign tokens that let an application connect to a signaling server. Keys belong to no signaling server or application; the registry is the source of truth for key material before any endpoint mints or serves it.

## Requirements

### Requirement: Signing key records

The portal SHALL persist signing keys in its dedicated database, each carrying a required name, a signing algorithm, a public key, a private key, an enabled flag, and optimistic-locking and soft-delete fields. Keys SHALL be global to the portal — owned by no signaling server or application — and a key's record id SHALL serve as its JWT `kid`. Supported algorithms SHALL be RS256, RS384, RS512, ES256, ES384, ES512, and EdDSA, defaulting to RS256.

#### Scenario: Keys are portal-global

- **WHEN** a signing key is registered
- **THEN** it carries no signaling server or application ownership and appears in the same list regardless of which servers or applications exist

#### Scenario: Record id is the kid

- **WHEN** a JWT signed by a signing key needs a `kid`
- **THEN** the key's record id identifies it

#### Scenario: Unsupported algorithm rejected

- **WHEN** a signing key is submitted with an algorithm outside the supported set
- **THEN** the submission is rejected with a validation error

### Requirement: Private key secrecy

A signing key's `private_key` SHALL be stored only as ciphertext produced by the portal's key-encryption secret — never as plaintext. The plaintext private key SHALL NOT be rendered back into any form or response, and removal SHALL null the stored `private_key` in the same write that marks the record deleted, so a deleted row carries no usable secret.

#### Scenario: Stored value is ciphertext

- **WHEN** a signing key row is inspected in the database
- **THEN** its `private_key` value is ciphertext, not the submitted PEM

#### Scenario: Private key never echoed

- **WHEN** any page, form, or error re-renders after a key submission
- **THEN** the plaintext private key is not present in the output

#### Scenario: Removal wipes the secret

- **WHEN** a signing key is removed
- **THEN** its `private_key` is null on the soft-deleted record

### Requirement: Registering a pasted key pair

The portal SHALL accept an admin-submitted key pair — name, algorithm, public key, private key, and enabled flag — and SHALL validate it before insert: the private key must parse, its key type must fit the selected algorithm, and the public key derived from it must equal the submitted `public_key`. A submission failing any check SHALL be rejected with a field error and store nothing.

#### Scenario: Valid pair registered

- **WHEN** an admin submits a name, an algorithm, and a matching public/private key pair of the algorithm's key type
- **THEN** the signing key is created and listed

#### Scenario: Unparseable private key

- **WHEN** the submitted `private_key` cannot be parsed as a key
- **THEN** the submission is rejected with a `private_key` error

#### Scenario: Key type does not fit the algorithm

- **WHEN** an RSA key pair is submitted with an elliptic-curve or EdDSA algorithm selected
- **THEN** the submission is rejected with an algorithm-related error

#### Scenario: Public key mismatch

- **WHEN** the submitted `public_key` does not equal the public half derived from the submitted `private_key`
- **THEN** the submission is rejected with a `public_key` error

### Requirement: Generating a key pair

The portal SHALL be able to generate a key pair server-side for a selected supported algorithm and register it in one step, returning the generated public key to the caller for one-time display. The plaintext private key SHALL exist only transiently inside that call.

#### Scenario: Generated key registered

- **WHEN** an admin requests a generated key for a supported algorithm with a name and enabled flag
- **THEN** a signing key is created whose stored public key matches the generated pair, and the public key is shown once

#### Scenario: Private key not recoverable later

- **WHEN** the generated key is viewed again after creation
- **THEN** only its stored public key is available — the plaintext private key is not

### Requirement: Signing key management

The portal SHALL let an admin rename a signing key, toggle its enabled flag, and remove it. `algorithm`, `public_key`, and `private_key` SHALL be immutable after creation; removal SHALL be a soft delete after which the key no longer appears in the list.

#### Scenario: Rename

- **WHEN** an admin saves a new name for a signing key
- **THEN** the key is listed under the new name

#### Scenario: Toggle enabled

- **WHEN** an admin toggles a signing key's enabled flag
- **THEN** the flag updates without requiring any other field

#### Scenario: Immutable key material

- **WHEN** a signing key exists
- **THEN** its algorithm, public key, and private key cannot be edited — only name and enabled

#### Scenario: Removed key disappears

- **WHEN** an admin confirms removal of a signing key
- **THEN** the key no longer appears in the signing keys list

### Requirement: Signing keys page

The portal SHALL serve a signing keys page at `signing-keys` under the portal mount path, restricted to authenticated portal admins. The page SHALL list all live signing keys with their name, key id, algorithm, a masked public key expandable to the full PEM, and an enabled toggle; provide an add action offering paste and generate modes with an algorithm selector; and offer rename and remove actions per key.

#### Scenario: Page requires authentication

- **WHEN** an unauthenticated visitor requests the signing keys page
- **THEN** they are redirected to the portal sign-in page

#### Scenario: Add via paste

- **WHEN** an admin opens the add modal in paste mode and submits a valid key pair
- **THEN** the new signing key appears in the table

#### Scenario: Add via generate

- **WHEN** an admin opens the add modal in generate mode, picks an algorithm, and saves
- **THEN** the new signing key appears in the table and its public key is revealed once

#### Scenario: Reveal public key

- **WHEN** an admin expands a masked public key
- **THEN** the full public key PEM is displayed for copying

#### Scenario: Row actions

- **WHEN** an admin opens a key's row actions
- **THEN** rename and remove actions are available
