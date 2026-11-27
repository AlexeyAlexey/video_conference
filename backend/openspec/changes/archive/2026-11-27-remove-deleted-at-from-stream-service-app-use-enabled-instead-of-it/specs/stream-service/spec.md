# Spec Delta

## REMOVED Requirements

### Requirement: Stream service app records

**Reason**: The `deleted_at` column is dropped, so the "reusing a
deleted app's name" scenario is obsolete — deleted rows can no longer
exist. Re-added as `Stream service app record`.

**Migration**: None — the column drop is a schema migration; disabled
apps hold their names like every other app.

## MODIFIED Requirements

### Requirement: Stream service apps page

An authenticated admin SHALL be able to open `/admin/stream-service/apps`
listing all apps, add an app (id, name, host), rename it and
edit its host through per-field controls, toggle its `enabled` flag with
a per-row checkbox, and mark or unmark it as `self` (this deployment)
with the marker shown in the list — there SHALL be no whole-row edit
form and no delete control; apps cannot be removed. Validation errors
SHALL be shown inline.

#### Scenario: Editing a single field

- **WHEN** an admin activates the edit control on an app's host and
  saves a new base URL
- **THEN** only `host` changes; `id`, `name`, `self`, and `enabled` are
  untouched

#### Scenario: Marking an app as self

- **WHEN** an admin activates the `self` control on an app and no other
  app is marked
- **THEN** the app is marked `self` and the list shows the marker

#### Scenario: Toggling enabled

- **WHEN** an admin checks or unchecks an app's enabled checkbox
- **THEN** the app's `enabled` flag is set accordingly and the list
  reflects it

#### Scenario: No delete control

- **WHEN** an admin views an app row
- **THEN** no remove or delete control is offered — apps cannot be
  removed

### Requirement: At most one self app

At most one stream service app SHALL carry the `self` flag.
A write attempting to mark a second app `self` SHALL be rejected.
Unmarking the self app SHALL free the flag for another app.

#### Scenario: Marking a second app is rejected

- **WHEN** one app already carries `self` and an admin marks another app
  `self`
- **THEN** the write fails with a `self` error and the first app's flag
  is unchanged

#### Scenario: Unmarking frees the flag

- **WHEN** the self app is unmarked
- **THEN** a different app may be marked `self`

### Requirement: Self app credential resolution

The system SHALL provide an operation returning the `self` app's `host`
and the decrypted secret of its enabled API key, for making remote API
calls on this deployment's own behalf. It SHALL report an error when no
enabled app is marked `self`, the self app has no enabled key, or the
stored secret fails to decrypt.

#### Scenario: Self credential resolves

- **WHEN** an enabled app is marked `self` and has an enabled API key
- **THEN** the operation returns that app's `host` and the key's
  decrypted plaintext secret

#### Scenario: No self app

- **WHEN** no app is marked `self`
- **THEN** the operation reports an error

## ADDED Requirements

### Requirement: Stream service app record

Each app SHALL have an admin-entered UUID primary key, a `name` unique
among all apps, a `host` base URL, `self` and `enabled` flags defaulting
to false, a `lock_version`, and timestamps. Apps SHALL NOT be
deletable — `enabled` deactivates an app.

#### Scenario: Creating an app with a custom id

- **WHEN** an admin submits a new app with a valid UUID id, a name, and
  a host like `https://stream.example.com`
- **THEN** the app is stored with exactly that id, `self` false, and
  `enabled` false

#### Scenario: Rejecting a duplicate name

- **WHEN** an admin submits an app whose name matches another app
- **THEN** the changeset reports a uniqueness error on `name`

#### Scenario: A disabled app's name stays taken

- **WHEN** an admin submits an app whose name matches only a disabled
  app
- **THEN** the changeset reports a uniqueness error on `name`

### Requirement: Disabled apps resolve no remote credential

Resolving an app's remote credential SHALL require the app to be
enabled. A disabled app resolves the same error as an app with no
enabled key, and the portal UI SHALL treat it as having no usable
credential.

#### Scenario: Remote mutation on a disabled app fails before the call

- **WHEN** a remote-synchronized signing key operation — publish,
  enable, disable, remove, or `key_id` assignment — runs for a disabled
  app
- **THEN** the operation fails with the no-enabled-credential error and
  no remote request is made

#### Scenario: Disabled app shows no usable credential

- **WHEN** an app is disabled but holds an enabled API key
- **THEN** the portal reports the app as having no enabled credential —
  the Publish action is disabled with the "No enabled API key"
  indication

### Requirement: Disabled self app resolves no credential

A disabled app marked `self` SHALL NOT produce a credential — the
self-credential operation SHALL report the same error as when no app is
marked `self`.

#### Scenario: Disabled self app

- **WHEN** the only app marked `self` is disabled
- **THEN** the self-credential operation reports an error
