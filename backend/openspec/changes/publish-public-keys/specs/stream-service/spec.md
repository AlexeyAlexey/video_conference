# Spec Delta

## MODIFIED Requirements

### Requirement: Signing key management

The admin SHALL rename a key, edit its `key_id`, toggle `enabled`, and
manage each key through a per-row actions menu — no whole-row edit form,
and no control that changes a key's app. The menu SHALL offer "Publish"
and "Remove". Clicking a key's masked public key cell SHALL reveal the
full public key (e.g., in a modal). Validation errors SHALL be shown
inline.

#### Scenario: Row actions live in a menu

- **WHEN** an admin clicks a signing key's row actions menu control
- **THEN** a menu opens offering "Publish" and "Remove"

#### Scenario: Revealing a public key

- **WHEN** an admin clicks a signing key's masked public key cell
- **THEN** the full public key is displayed for copying

#### Scenario: Editing a single field

- **WHEN** an admin sets a `key_id` on a signing key that had none and
  saves
- **THEN** only `key_id` changes; name, keys, enabled, and app are
  untouched

#### Scenario: Confirming a delete

- **WHEN** an admin picks "Remove" from a signing key's menu and confirms
- **THEN** the key is soft-deleted with its `private_key` wiped and
  disappears from the list

### Requirement: Remote API client scope

The system SHALL provide a REST API client scope that calls the remote
stream service API using an app's `host` as base URL and a key's
decrypted secret sent as the `X-API-Key` header. It SHALL expose the
remote `connection-info` (accepting 1–4 country codes) and
`available-countries` endpoints, and the application `public-keys`
endpoints `add`, `enable`, `disable`, and `remove`, returning response
bodies on success and the HTTP status with error body on failure.

#### Scenario: Fetching connection info

- **WHEN** the client requests connection info for an app whose host is
  `https://stream.example.com` with codes `["us", "gb"]`
- **THEN** it issues `GET
  https://stream.example.com/stream-server-admin/api/application/connection-info`
  with the `X-API-Key` header and both `country_codes` params, and
  returns the JSON array

#### Scenario: Adding a public key

- **WHEN** the client publishes a key for an app whose host is
  `https://stream.example.com`
- **THEN** it issues `POST
  https://stream.example.com/stream-server-admin/api/application/public-keys/add`
  with the `X-API-Key` header and the key parameters, and returns the
  response body carrying the remote `key_id`

#### Scenario: Mutating a published key

- **WHEN** the client enables, disables, or removes a published key
- **THEN** it issues `POST` to the matching
  `/stream-server-admin/api/application/public-keys/{enable,disable,remove}`
  endpoint with the `key_id` param, and returns the response body

#### Scenario: Remote rejects the credential

- **WHEN** the remote service responds 401
- **THEN** the client returns an error carrying the 401 status and the
  remote error body, without raising

### Requirement: Signing private keys stored encrypted and hidden

The `private_key` SHALL be persisted only as AES-256-GCM ciphertext.
The plaintext SHALL NOT be stored in the database, in logs, or in any
other persistent form, SHALL NOT be displayed anywhere — before or
after creation — and SHALL NOT be decrypted for, or included in, any
request. Publishing a key transmits only its `public_key`.

#### Scenario: Reading back a signing key

- **WHEN** a stored signing key is loaded from the database
- **THEN** its `private_key` field holds ciphertext and is never the
  plaintext

#### Scenario: Private key never rendered

- **WHEN** an admin opens any page, modal, or editing control for a
  signing key
- **THEN** no private key material is shown in any form

#### Scenario: Private key never transmitted

- **WHEN** a signing key is published or a published key is enabled,
  disabled, or removed
- **THEN** the remote request carries no private key material — only the
  `public_key` on publish, and the `key_id` on mutations

## ADDED Requirements

### Requirement: Publishing a signing key

A signing key is published when its `key_id` is set — the id of the
matching remote public-key record. Publishing an unpublished key SHALL
call the remote `public-keys/add` endpoint with the key's `public_key`,
`algorithm`, `enabled` (false — unpublished keys are always disabled),
`name`, and `external_id` set to the signing key's own id, then store
the returned `key_id` on the key. The Publish menu item SHALL be
disabled when publishing cannot run.

#### Scenario: Publishing a key

- **WHEN** an admin picks "Publish" on a key whose `key_id` is unset
- **THEN** the remote add endpoint is called with the key's `public_key`,
  `algorithm`, `enabled` false, `name`, and `external_id` equal to the
  signing key's id, and the returned `key_id` is stored on the key

#### Scenario: Retried publish does not duplicate

- **WHEN** a publish is attempted again for a key whose remote add
  already succeeded but whose `key_id` was not yet stored
- **THEN** the remote returns the existing record's `key_id` for the same
  `external_id`, it is stored on the key, and no duplicate remote key is
  created

#### Scenario: Publish disabled for a published key

- **WHEN** a key's `key_id` is set
- **THEN** its Publish menu item is disabled with the tooltip "Key is
  already published"

#### Scenario: Publish disabled without a credential

- **WHEN** the app has no enabled API key
- **THEN** an unpublished key's Publish menu item is disabled with the
  tooltip "No enabled API key"

#### Scenario: Publish failure leaves the key unpublished

- **WHEN** the remote service rejects or cannot serve a publish request
- **THEN** the key's `key_id` remains unset and an error is surfaced to
  the admin

### Requirement: Remote-synchronized mutations on published keys

Enabling, disabling, or removing a published key SHALL call the matching
remote endpoint first and change local state only after a remote
success, so local state never claims something the remote disagrees
with. A remote 404 on remove SHALL count as already removed; other
remote failures SHALL abort the operation with an error. Unpublished
keys SHALL keep local-only mutation behavior.

#### Scenario: Toggling enabled synchronizes the remote

- **WHEN** an admin toggles `enabled` on a published key
- **THEN** the remote enable or disable endpoint is called with the
  key's `key_id` first, and the local `enabled` flag is updated only
  after the remote call succeeds

#### Scenario: Remote failure on toggle leaves local state untouched

- **WHEN** the remote enable or disable call fails — including a 404
  for a `key_id` the remote no longer knows
- **THEN** the key's `enabled` flag and `key_id` are unchanged and an
  error is surfaced to the admin

#### Scenario: Removing a published key removes the remote key first

- **WHEN** an admin confirms "Remove" on a published key
- **THEN** the remote remove endpoint is called with the key's `key_id`,
  and only after it succeeds is the key soft-deleted locally with its
  `private_key` wiped

#### Scenario: Remote already removed still deletes locally

- **WHEN** the remote remove call responds 404 because the key is
  already gone remotely
- **THEN** the local soft-delete still proceeds

#### Scenario: Remote failure on remove keeps the key

- **WHEN** the remote remove call fails other than with a 404
- **THEN** the key is not deleted and an error is surfaced to the admin

#### Scenario: Removing an unpublished key stays local

- **WHEN** an admin confirms "Remove" on a key whose `key_id` is unset
- **THEN** no remote call is made and the key is soft-deleted locally

### Requirement: Changing or clearing the key id unpublishes the old key

Saving a blank or different `key_id` on a published key SHALL ask for
confirmation with the message "If you remove key id, key will be
unpublished." On confirmation a repoint SHALL sync the new `key_id` to
the key's `enabled` flag remotely, then remote-remove the old `key_id`;
clearing SHALL remote-remove it. A remote 404 on the old key counts as
already removed; other failures abort the edit. Saving a `key_id` on an
unpublished key SHALL mark it published without any remote call.

#### Scenario: Clearing the key id asks for confirmation

- **WHEN** an admin saves the key id form with a blank value on a
  published key
- **THEN** a confirmation is shown with the message "If you remove key
  id, key will be unpublished." and the `key_id` stays set until
  confirmed

#### Scenario: Repointing the key id asks for confirmation

- **WHEN** an admin saves the key id form with a different non-blank
  value on a published key
- **THEN** the same confirmation is shown and the `key_id` stays set to
  the old value until confirmed

#### Scenario: Confirming a repoint syncs the new key

- **WHEN** an admin confirms a repoint to a different `key_id`
- **THEN** remote enable or disable matching the key's `enabled` flag is
  called on the new `key_id`, the old `key_id` is remote-removed, and
  the new value is stored

#### Scenario: Confirming a clear unpublishes the old key

- **WHEN** an admin confirms clearing the `key_id`
- **THEN** the old `key_id` is remote-removed, the local `key_id` is
  cleared, and the key is unpublished and disabled

#### Scenario: Unknown new key id aborts the repoint

- **WHEN** the remote enable or disable call on the new `key_id` fails
- **THEN** the old `key_id` is kept locally and remotely untouched, and
  an error is surfaced to the admin

#### Scenario: Remote already removed still applies the edit

- **WHEN** the remote remove call responds 404
- **THEN** the submitted `key_id` value is still stored

#### Scenario: Remote failure keeps the old key id

- **WHEN** the remote remove call fails other than with a 404
- **THEN** the `key_id` stays set to the old value and an error is
  surfaced to the admin

#### Scenario: Cancelling keeps the key id

- **WHEN** an admin dismisses the unpublish confirmation
- **THEN** the `key_id` is unchanged and no remote call is made

#### Scenario: Setting a key id publishes the key

- **WHEN** an admin saves a non-blank `key_id` on a key that had none
- **THEN** the `key_id` is stored, the key counts as published, and no
  remote call is made
