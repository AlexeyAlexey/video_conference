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
endpoints `add`, `get`, `enable`, `disable`, and `remove`,
returning response bodies on success and the HTTP status with error
body on failure.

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

#### Scenario: Fetching a remote public key

- **WHEN** the client requests a remote public key record
- **THEN** it issues `GET
  https://stream.example.com/stream-server-admin/api/application/public-keys/get`
  with the `X-API-Key` header and the `key_id` query param, and
  returns the response body carrying the key record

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

### Requirement: A published key's key id cannot be changed

A published key's `key_id` is immutable — any different value, blank
or repoint, is rejected with no remote call; unpublishing happens only
by deleting the key. Setting a `key_id` — on an unpublished key or at
key registration — SHALL be a valid UUID and fetch the remote record,
requiring `enabled`, `algorithm`, and the public key (newlines
ignored) to match. A mismatch is rejected — echoing both values for
`enabled`/`algorithm`, never the key material.

#### Scenario: Changing a published key id is rejected

- **WHEN** an admin saves the key id form with a different value —
  blank or another id — on a published key
- **THEN** the edit is rejected, no remote call is made, the `key_id`
  stays set to the old value, and an error is surfaced

#### Scenario: Submitting the current value is a no-op

- **WHEN** an admin saves the key id form with the value the key
  already has
- **THEN** the key is returned unchanged — no database write and no
  remote call are made

#### Scenario: Unknown new key id aborts the edit

- **WHEN** the remote record fetch on the new `key_id` fails —
  including a 404 for an id the remote does not know
- **THEN** the `key_id` is unchanged locally and remotely, and an error
  is surfaced to the admin

#### Scenario: Setting a key id publishes the key

- **WHEN** an admin saves a non-blank `key_id` on a key that had none
- **THEN** the id's remote record is fetched — validating the id
  remotely — its public key, `enabled` flag, and `algorithm` are
  compared to the local record, the `key_id` is stored on a match,
  and no other remote call is made

#### Scenario: Mismatched remote values abort the edit

- **WHEN** the remote record's public key, `enabled` flag, or
  `algorithm` differs from the local record's
- **THEN** the `key_id` is not stored, no remote mutation is made, and
  an error is surfaced — showing both values for `enabled` and
  `algorithm`, only the fact of the difference for the public key

#### Scenario: A non-UUID key id is rejected locally

- **WHEN** a `key_id` that is not a valid UUID is submitted — at key
  registration or when setting it on an unpublished key
- **THEN** the submission is rejected with a format error and no
  remote call is made

#### Scenario: Creating a key with a key id checks the remote record

- **WHEN** an admin registers a signing key with a non-blank `key_id`
- **THEN** the remote record is fetched and its `key`, `enabled` flag,
  and `algorithm` compared to the submitted values before insert — a
  match creates the key; a mismatch, fetch failure, or missing
  credential aborts with no local record and an error surfaced

### Requirement: A key id is unique per app

A signing key's `(stream_service_app_id, key_id)` pair SHALL be unique
among live records — enforced by a partial unique index excluding
soft-deleted rows and unset `key_id`s — so two live keys in the same
app cannot point at the same remote record.

#### Scenario: Duplicate key id is rejected

- **WHEN** a key is created or updated with a `key_id` already held by
  another live key in the same app
- **THEN** the write is rejected with a `key_id` "has already been
  taken" error and no local change is made

#### Scenario: Deleted keys free their key id

- **WHEN** a key holding a `key_id` is soft-deleted
- **THEN** a new key in the same app may take that `key_id`
