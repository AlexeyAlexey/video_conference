# Signaling Server Applications Specification

## Purpose

Manages third-party applications that integrate with the signaling
server, so the portal can register, organize, and enable or disable the
applications allowed to use each signaling channel.

## Requirements

### Requirement: Application records

Each application SHALL have a UUID primary key, a name, an optional
description, an enabled flag, a `channel_name`, a `lock_version`, and
timestamps. Application names SHALL NOT be required to be unique.

#### Scenario: Create an application

- **WHEN** a portal admin submits a new application with a name, a
  channel name, and optional description
- **THEN** an application record with a generated UUID id, the enabled
  flag set to true, a `lock_version` of 1, and timestamps is persisted

#### Scenario: Duplicate application name allowed

- **WHEN** a portal admin submits an application whose name is already
  used by another application
- **THEN** the application is created normally

#### Scenario: Blank application name rejected

- **WHEN** a portal admin submits an application without a name
- **THEN** the application is not created and a validation error is shown

### Requirement: Application channel name

Each application SHALL carry a `channel_name` chosen at creation time
from a fixed list of channel names (`shared_link_conference`,
`phone_call`). The `channel_name` SHALL be required and SHALL be
immutable: no update path SHALL change it after creation.

#### Scenario: Channel name picked from the list

- **WHEN** a portal admin submits a new application with a channel name
  from the fixed list
- **THEN** the application is persisted with that `channel_name`

#### Scenario: Missing channel name rejected

- **WHEN** a portal admin submits a new application without a channel
  name
- **THEN** the application is not created and a validation error is shown

#### Scenario: Unknown channel name rejected

- **WHEN** a create is attempted with a channel name not in the fixed
  list
- **THEN** the application is not created and a validation error is shown

#### Scenario: Channel name cannot be edited

- **WHEN** an existing application is renamed, its description is
  updated, or its enabled flag is toggled
- **THEN** its `channel_name` remains unchanged

### Requirement: Channel name display labels

Channel names SHALL be displayed with human-friendly labels (for example
`shared_link_conference` as "Shared link conference") everywhere the
portal presents them, including the creation form options and the
applications list.

#### Scenario: Options show labels

- **WHEN** a portal admin opens the new application form
- **THEN** the channel name choices are shown with their human-friendly
  labels, not the raw constant values

#### Scenario: List shows the label

- **WHEN** the applications page lists an application
- **THEN** its channel is shown with the human-friendly label

### Requirement: Application management in the portal

Authenticated portal admins SHALL be able to list all applications and
to create, rename, edit the description of, and enable/disable
applications from the portal. There SHALL be no delete action.

#### Scenario: Applications list

- **WHEN** a portal admin opens the applications page
- **THEN** all applications are listed with their id, name, channel name
  label, description, and enabled state

#### Scenario: Rename an application

- **WHEN** a portal admin saves a new name for an application
- **THEN** the application record reflects the new name

#### Scenario: Edit a description

- **WHEN** a portal admin saves a new description for an application
- **THEN** the application record reflects the new description

#### Scenario: Disable an application

- **WHEN** a portal admin disables an enabled application
- **THEN** the application's enabled flag becomes false

### Requirement: Application API key record

The system SHALL persist each application API key in the portal
database with a UUID primary key, a required non-unique `name`, an
optional `description`, a unique `prefix` holding the secret's
`"saak_" <> prefix_id` lookup prefix, a secret stored only as a hash,
a required `application_id` association, an `enabled` flag defaulting
to true, a `lock_version` defaulting to 1, and timestamps. The hashed
secret SHALL be unique within one application.

#### Scenario: Creating a key

- **WHEN** an application API key is created with a name for a chosen application
- **THEN** the record is persisted with the given name, `enabled` true by default, and `lock_version` 1

#### Scenario: Duplicate key name allowed

- **WHEN** an application already has an API key named "customer-backend"
- **THEN** creating another API key named "customer-backend" on the same application succeeds

### Requirement: Optimistic concurrency for application API keys

Every update of an application API key SHALL be guarded by the
record's `lock_version`: the write succeeds only when the persisted
`lock_version` still matches the version the caller loaded, and a
successful write increments it. A write attempted against a stale
record version SHALL fail and report the record as stale through the
normal error channel — it SHALL NOT raise an unhandled exception.

#### Scenario: Stale update rejected

- **WHEN** two admins load the same API key and both submit updates, the second write using the outdated `lock_version`
- **THEN** the second write fails with a stale-record error on the `lock_version` field and the first write's change is preserved

### Requirement: API key secret generation and one-time display

The system SHALL generate a random API key secret when an application
API key is created. The plaintext secret SHALL be displayed to the
admin exactly once, immediately after creation, and SHALL NOT be
retrievable or displayed again afterwards.

#### Scenario: Secret shown once

- **WHEN** an admin saves the new API key form successfully
- **THEN** the generated plaintext secret is displayed once with a copy affordance, and is not shown on any later page load

### Requirement: API key secrets stored hashed

Application API key secrets SHALL be persisted only as a bcrypt hash.
The plaintext secret SHALL NOT be stored in the database, in logs, or
in any other persistent form.

#### Scenario: Only the hash is persisted

- **WHEN** an application API key is created
- **THEN** the database row contains a bcrypt hash of the secret and no column holds the plaintext secret

### Requirement: Shared API key secret generation

Application API key secrets SHALL be generated by the same shared
secret-generation module as the portal's other credential scopes, so
every scope uses one implementation for creating and hashing secrets.
A generated secret SHALL have the structure
`env_prefix <> "_" <> prefix_id <> "_" <> <random>` where `env_prefix`
is `"saak"` ("signaling application api key") and `prefix_id` is an
independently generated id.

#### Scenario: Secrets share generation logic

- **WHEN** an application API key is created
- **THEN** its secret is produced by the shared generation logic with the `"saak"` scope prefix and stored as a bcrypt hash

### Requirement: Application API keys page and required application filter

An authenticated portal admin SHALL be able to open a page at
`/signaling-server-admin/applications/api-keys` for managing
application API keys. The page SHALL offer a required application
filter whose searchable options read "name (channel label)". There
SHALL be no option to select all applications; until an application is
chosen the page SHALL prompt the admin to pick one and SHALL NOT list
keys or offer adding a key. The chosen application SHALL be reflected
in the page URL.

#### Scenario: Prompt before an application is picked

- **WHEN** an admin opens the page with no application selected
- **THEN** the page shows a prompt to select an application, lists no keys, and the add action is unavailable

#### Scenario: Filtering keys by application

- **WHEN** an admin picks an application in the filter
- **THEN** the page lists that application's API keys and the URL carries the chosen application id

#### Scenario: Key prefix shown

- **WHEN** the page lists an application's API keys
- **THEN** each key row shows its `prefix` in an API KEY column with a copy affordance

#### Scenario: Searching filter options

- **WHEN** an admin types in the filter's search field
- **THEN** the application options are narrowed by the typed text

### Requirement: Application API key management

An authenticated portal admin SHALL be able to add an API key for the
filtered application through a modal whose form shows the application
read-only as "name (channel label)" and accepts name, description, and
enabled. The admin SHALL rename a key, edit its description, and toggle
its enabled flag through per-field controls — there SHALL be no
whole-row edit form and no delete action. Validation errors SHALL be
shown inline.

#### Scenario: Adding a key through the modal

- **WHEN** an admin with an application selected activates "Add API key" and submits a valid form
- **THEN** the key is created for the filtered application and the one-time secret is displayed

#### Scenario: Renaming a key

- **WHEN** an admin activates the rename control on a key row and saves a new name
- **THEN** the key's name is updated

#### Scenario: Editing a key's description

- **WHEN** an admin activates the description control on a key row and saves
- **THEN** the key's description is updated

#### Scenario: Toggling enabled

- **WHEN** an admin toggles a key's enabled checkbox
- **THEN** the key's enabled flag flips without a page reload

#### Scenario: Blank name rejected

- **WHEN** an admin submits the add form or a rename without a name
- **THEN** the change is rejected with an inline validation error

### Requirement: Truncated descriptions in the API keys list

Descriptions longer than 50 characters SHALL be truncated with an
ellipsis in the API keys list, and SHALL expand to the full text when
activated.

#### Scenario: Expand a truncated description

- **WHEN** a portal admin activates a truncated description in the API keys list
- **THEN** the full description is displayed

### Requirement: Optimistic concurrency for applications

Every update of an application SHALL be guarded by the record's
`lock_version`: the write succeeds only when the persisted
`lock_version` still matches the version the caller loaded, and a
successful write increments it. A write attempted against a stale record
version SHALL fail and report the record as stale through the normal
error channel — it SHALL NOT raise an unhandled exception.

#### Scenario: Stale update rejected

- **WHEN** two admins load the same application and both submit updates,
  the second write using the outdated `lock_version`
- **THEN** the second write fails with a stale-record error on the
  `lock_version` field and the first write's change is preserved

### Requirement: Truncated descriptions in the applications list

Descriptions longer than 50 characters SHALL be truncated with an
ellipsis in the applications list, and SHALL expand to the full text
when activated.

#### Scenario: Expand a truncated description

- **WHEN** a portal admin activates a truncated description in the
  applications list
- **THEN** the full description is displayed

### Requirement: Application lifecycle events

Each application mutation SHALL append a domain event to the
application's event stream in the signaling portal's event store in the
same transaction as the record change, so both commit or roll back
together. Create, rename, description edit, enable, and disable append
`ApplicationAdded`, `ApplicationRenamed`,
`ApplicationDescriptionUpdated`, `ApplicationEnabled`, and
`ApplicationDisabled` respectively.

#### Scenario: Creating an application emits an added event

- **WHEN** an application is created
- **THEN** an `ApplicationAdded` event is stored on the created
  application's stream with its `name`, `description`, `enabled`, and
  `channel_name` values

#### Scenario: Renaming an application emits a renamed event

- **WHEN** an application is renamed
- **THEN** an `ApplicationRenamed` event is stored on the
  application's stream with its new `name`

#### Scenario: Editing a description emits an updated event

- **WHEN** an application's description is updated
- **THEN** an `ApplicationDescriptionUpdated` event is stored on the
  application's stream with its new `description`

#### Scenario: Toggling enabled emits the matching event

- **WHEN** an application is enabled or disabled
- **THEN** an `ApplicationEnabled` or `ApplicationDisabled`
  event is stored on the application's stream

#### Scenario: Failed mutation records no event

- **WHEN** an application mutation fails, for example a blank name or a
  stale `lock_version`
- **THEN** no event is stored for that mutation and the application
  record is unchanged

### Requirement: Application events carry lock_version

Every application event SHALL carry the application's `lock_version`
after the mutation it describes: 1 for `ApplicationAdded` and the
incremented value for updates.

#### Scenario: Add event carries initial lock_version

- **WHEN** an application is created
- **THEN** its `ApplicationAdded` event's `lock_version` is 1

#### Scenario: Update events carry the incremented lock_version

- **WHEN** an application whose `lock_version` is N is renamed, its
  description updated, or its enabled flag toggled
- **THEN** the stored event's `lock_version` is N + 1

### Requirement: Responsive applications UI

The applications and API keys pages SHALL render a usable layout
across mobile, tablet, and desktop viewport sizes. The API keys data
table SHALL scroll horizontally inside its container rather than
overflowing the page.

#### Scenario: Mobile viewport

- **WHEN** a portal admin opens the applications or API keys page on a small viewport
- **THEN** the list, form, and actions are reachable and usable without horizontal scrolling of the page

#### Scenario: Desktop viewport

- **WHEN** a portal admin opens the applications or API keys page on a desktop viewport
- **THEN** the layout renders correctly with content appropriately sized and aligned
