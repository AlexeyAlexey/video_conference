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

Every update of an app SHALL be guarded by the record's `lock_version`:
the write succeeds only when the persisted `lock_version` still matches
the version the caller loaded, and a successful write increments it. A
write attempted against a stale record version SHALL fail and report the
record as stale through the normal error channel — it SHALL NOT raise an
unhandled exception.

#### Scenario: Stale edit fails

- **WHEN** two admins load the same app and both submit a rename, the
  second writer's persisted `lock_version` no longer matching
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
