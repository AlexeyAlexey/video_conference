# Signaling Service Specification

## Purpose

Keeps a local registry in the admin portal of remote signaling service
applications — their ids, hosts, and channel bindings — so the main app
can be managed as a registered signaling application.

## Requirements

### Requirement: Signaling service app record

Each app SHALL have an admin-entered string primary key, a `name`, an
optional `description`, a `host` base URL, a `channel_name`, `self` and
`enabled` flags defaulting to false, a `lock_version`, and timestamps.
App ids SHALL be unique. App names SHALL NOT be required to be unique.
Apps SHALL NOT be deletable — `enabled` deactivates an app.

#### Scenario: Creating an app with a custom id

- **WHEN** an admin submits a new app with a string id, a name, a
  host like `https://signaling.example.com`, and a channel
- **THEN** the app is stored with exactly that id, `self` false, and
  `enabled` false

#### Scenario: Rejecting a duplicate id

- **WHEN** an admin submits a new app whose id matches another app's id
- **THEN** the changeset reports a uniqueness error on `id`

#### Scenario: Rejecting an invalid host

- **WHEN** an admin submits an app whose host lacks a scheme or hostname
- **THEN** the changeset reports an error on `host`

#### Scenario: Duplicate names are allowed

- **WHEN** an admin submits an app whose name matches another app
- **THEN** the app is created without a uniqueness error on `name`

### Requirement: App channel name

Each app SHALL carry a `channel_name` chosen at creation time from a
fixed list (`shared_link_conference`, `phone_call`). The `channel_name`
SHALL be required and SHALL be immutable: no update path SHALL change it
after creation.

#### Scenario: Choosing a channel at creation

- **WHEN** an admin submits a new app with `channel_name` set to
  `shared_link_conference` or `phone_call`
- **THEN** the app is stored bound to that channel

#### Scenario: Rejecting an unknown channel name

- **WHEN** an admin submits a new app with a `channel_name` outside the
  fixed list
- **THEN** the changeset reports an inclusion error on `channel_name`

#### Scenario: Channel name cannot be edited

- **WHEN** any update is applied to a stored app — rename, description
  edit, host edit, self or enabled change
- **THEN** the stored `channel_name` is unchanged

### Requirement: Channel name display labels

Channel names SHALL be displayed with human-friendly labels (for
example `shared_link_conference` as "Shared link conference") everywhere
the portal presents them, including the creation form options and the
apps list.

#### Scenario: Options and list show labels

- **WHEN** the channel picker options or an app's channel are rendered
- **THEN** they read "Shared link conference" or "Phone call", not the
  raw channel name

### Requirement: At most one self app per channel

Marking an app `self` SHALL fail when another app on the same
`channel_name` already carries the flag. Apps on different channels MAY
be `self` simultaneously. Unmarking SHALL always be allowed.

#### Scenario: Marking a second app self on one channel fails

- **WHEN** an app on `phone_call` is marked `self` and an admin marks
  another `phone_call` app `self`
- **THEN** the write fails with an "only one app per channel can be
  marked as self" error on `self` and the first app's flag stands

#### Scenario: Self apps on different channels coexist

- **WHEN** one app on `shared_link_conference` is marked `self` and an
  admin marks a `phone_call` app `self`
- **THEN** both writes succeed and both apps carry the flag

#### Scenario: Unmarking frees the channel's self slot

- **WHEN** a `self` app is unmarked and an admin marks another app on
  the same channel `self`
- **THEN** the second write succeeds

### Requirement: App management in the portal

Authenticated admins SHALL be able to list all apps — including disabled
ones — and to create, rename, edit the description of, edit the host of,
enable/disable, and mark/unmark `self` on apps from the portal. There
SHALL be no delete action.

#### Scenario: Listing shows every app

- **WHEN** an admin opens the signaling service apps page
- **THEN** every stored app is listed, including disabled ones

#### Scenario: Per-field edits

- **WHEN** an admin edits an app's name, description, or host
- **THEN** only that field changes and the record's `lock_version`
  increments

#### Scenario: Enabling and disabling

- **WHEN** an admin toggles an app's enabled flag
- **THEN** the app is enabled or disabled in place and remains listed

### Requirement: Optimistic concurrency

Every update of an app or API key SHALL be guarded by the record's
`lock_version`: the write succeeds only when the persisted
`lock_version` still matches the version the caller loaded, and a
successful write increments it. A write attempted against a stale
record version SHALL fail and report the record as stale through the
normal error channel — it SHALL NOT raise an unhandled exception.

#### Scenario: Stale edit fails

- **WHEN** two admins load the same app and both submit a rename, the
  second writer's persisted `lock_version` no longer matching
- **THEN** the second write fails with a `lock_version` error and the
  first write's value stands

#### Scenario: Stale API key edit fails

- **WHEN** two admins load the same API key and both submit an edit,
  the second writer's persisted `lock_version` no longer matching
- **THEN** the second write fails with a `lock_version` error and the
  first write's value stands

### Requirement: Truncated descriptions in the apps list

Descriptions longer than 50 characters SHALL be truncated with an
ellipsis in the apps list, and SHALL expand to the full text when
activated.

#### Scenario: Long description truncated

- **WHEN** an app's description exceeds 50 characters
- **THEN** the apps list shows it truncated with an ellipsis

#### Scenario: Truncated description expands

- **WHEN** an admin activates a truncated description
- **THEN** the full description text is shown

### Requirement: Signaling service app API key records

Each API key SHALL have an autogenerated UUID primary key, a required
`name` (not unique), a required `signaling_service_app_id` referencing a
signaling service app, a required `api_key` secret, an `enabled` flag
(default `true`), a `lock_version`, a nullable `deleted_at`, and
timestamps. The secret SHALL be immutable after creation. At most one
enabled non-deleted key SHALL exist per app.

#### Scenario: Creating a key

- **WHEN** an admin submits a name and a plaintext secret for a selected
  app
- **THEN** a key record is created belonging to that app

#### Scenario: Secret is immutable

- **WHEN** any update is applied to a stored API key
- **THEN** the stored `api_key` value cannot be changed through it

#### Scenario: Enabling a second key is rejected

- **WHEN** an app already has an enabled key and an admin enables or
  adds another enabled key
- **THEN** the write fails with an "only one enabled API key per app"
  error on `enabled`

#### Scenario: Disabling or deleting frees the enabled slot

- **WHEN** an app has an enabled key that is then disabled or deleted
- **THEN** another key can be enabled for that app

### Requirement: API key secrets stored encrypted

The `api_key` secret SHALL be persisted only as AES-256-GCM ciphertext.
The plaintext SHALL NOT be stored in the database, in logs, or in any
other persistent form, and SHALL NOT be displayed again after creation.

#### Scenario: Reading back a key

- **WHEN** a stored API key is loaded from the database
- **THEN** its `api_key` field holds ciphertext that decrypts to the
  pasted secret and is never the plaintext itself

### Requirement: Key deletion wipes the secret

Deleting an API key SHALL additionally set its `api_key` to NULL in the
same write, so a deleted record carries no usable secret.

#### Scenario: Secret wiped on delete

- **WHEN** an admin deletes an API key
- **THEN** the soft-deleted row has `deleted_at` set and `api_key` NULL

### Requirement: API key soft delete

Deleting an API key SHALL set its `deleted_at` timestamp instead of
removing the row. Deleted keys SHALL be excluded from all list and get
operations and SHALL NOT appear anywhere in the portal UI.

#### Scenario: Deleted API key disappears

- **WHEN** an admin deletes an API key
- **THEN** it no longer appears in the API keys list or any get-by-id
  lookup

### Requirement: API keys page and required app filter

An authenticated admin SHALL be able to open
`/admin/signaling-service/apps/api-keys` to manage keys. The page SHALL
offer a required app filter whose searchable options are the app names.
There SHALL be no option to select all apps; until an app is chosen the
page SHALL prompt the admin to pick one and SHALL NOT list keys or offer
adding a key. The chosen app SHALL be reflected in the page URL.

#### Scenario: No app selected

- **WHEN** an admin opens the API keys page without a filter value
- **THEN** they see a prompt to select an app and no keys table

#### Scenario: Selecting an app

- **WHEN** an admin picks an app from the filter
- **THEN** the URL gains the app id and the page lists that app's keys

### Requirement: API key management

The admin SHALL add a key for the filtered app through a modal accepting
a name and the plaintext secret (a paste field, never a generator),
SHALL rename a key through a per-field control, and SHALL delete a key
after confirmation. The keys list SHALL identify each key by name
without ever revealing the stored secret.

#### Scenario: Pasting a secret

- **WHEN** an admin adds a key with name `prod` and a pasted `saak_...`
  secret
- **THEN** the key is stored encrypted and the plaintext is not shown
  again anywhere on the page

#### Scenario: Deleting a key

- **WHEN** an admin confirms deletion of a key
- **THEN** the row is soft-deleted with its secret wiped and disappears
  from the list

### Requirement: Self app credential resolution per channel

The system SHALL provide an operation taking a `channel_name` and
returning the enabled `self` app's `host` on that channel plus the
decrypted secret of its enabled API key, for making remote API calls on
this deployment's own behalf. It SHALL report an error when no enabled
app on the channel is marked `self`, the self app has no enabled key,
or the stored secret fails to decrypt.

#### Scenario: Self credential resolves

- **WHEN** an enabled app on `shared_link_conference` is marked `self`
  and has an enabled API key
- **THEN** the operation for that channel returns the app's `host` and
  the key's decrypted plaintext secret

#### Scenario: No self app on the channel

- **WHEN** no app on `phone_call` is marked `self`
- **THEN** the operation for `phone_call` reports an error

#### Scenario: Self app without an enabled key

- **WHEN** the enabled self app on a channel has no enabled API key
- **THEN** the operation reports an error distinct from the no-self-app
  error

### Requirement: Credential resolution requires enabled records

A disabled app marked `self` SHALL resolve the same error as when no
app is `self` on the channel, and a disabled API key SHALL resolve the
same error as no enabled key. The system SHALL provide an operation
reporting whether a given app is enabled and holds an enabled
non-deleted key.

#### Scenario: Disabled self app resolves no credential

- **WHEN** a channel's `self` app is disabled while holding an enabled
  key
- **THEN** the credential operation for that channel reports the same
  error as when no app is `self`

#### Scenario: Disabled key resolves no credential

- **WHEN** the self app on a channel is enabled but its only API key is
  disabled
- **THEN** the credential operation reports the no-enabled-key error

#### Scenario: Enabled-key check

- **WHEN** an app is disabled but holds an enabled API key
- **THEN** the check reports the app as having no enabled credential
