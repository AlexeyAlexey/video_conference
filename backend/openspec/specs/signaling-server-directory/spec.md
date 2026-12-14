# Signaling Server Directory Specification

## Purpose

Maintains the signaling server admin portal's registry of physical
signaling servers and records which applications each server is
assigned to.

## Requirements

### Requirement: Portal signaling server record

The system SHALL persist each portal signaling server with a UUID
primary key, a non-empty `name` that need not be unique, an optional
`description`, a unique non-empty `host` address string (ip, domain, or
ip:port) that is required at creation and immutable after creation, an
optional `country` location code, an optional `settings` map defaulting
to an empty map, and a `lock_version` integer defaulting to 1.

#### Scenario: Creating a signaling server

- **WHEN** a portal admin creates a signaling server with a name and
  host
- **THEN** the server is persisted with a generated UUID, an empty
  settings map, and `lock_version` 1

#### Scenario: Duplicate name allowed

- **WHEN** a portal admin creates or renames a signaling server using a
  name that another portal signaling server already has
- **THEN** the change succeeds, since the UUID is the server's identity

#### Scenario: Duplicate host rejected

- **WHEN** a portal admin creates a signaling server using a host that
  another portal signaling server already has
- **THEN** the change is rejected with a validation error

#### Scenario: Missing host rejected

- **WHEN** a portal admin creates a signaling server without a host or
  with a blank host
- **THEN** the change is rejected with a validation error and no server
  is persisted

#### Scenario: Host cannot be changed after creation

- **WHEN** a portal admin edits a persisted signaling server
- **THEN** no edit affordance for `host` is offered and the stored
  `host` remains unchanged

### Requirement: Optimistic concurrency for portal signaling servers

Every update of a portal signaling server SHALL be guarded by the
record's `lock_version`: the write succeeds only when the persisted
`lock_version` still matches the version the caller loaded, and a
successful write increments it. A write attempted against a stale
record version SHALL fail and report the record as stale through the
normal error channel — it SHALL NOT raise an unhandled exception.

#### Scenario: Successful update increments lock version

- **WHEN** a portal signaling server is renamed, re-described, or has
  its country changed
- **THEN** its persisted `lock_version` increases by one

#### Scenario: Stale update is rejected

- **WHEN** a signaling server is updated using a copy loaded before
  another update already committed
- **THEN** the operation fails reporting the record as stale and the
  persisted values are unchanged

### Requirement: Portal signaling server country location

The system SHALL store an optional `country` on each portal signaling
server as an ISO 3166-1 alpha-2 code. The new signaling server form and
the country edit modal SHALL offer the country as a searchable choice
of flag + country-name options including an empty choice, and the list
SHALL display each server's flag.

#### Scenario: Picking a country

- **WHEN** a portal admin opens the country selector for a signaling
  server
- **THEN** a searchable list of flag + country-name options is shown
  including an empty choice

#### Scenario: Flag shown in the list

- **WHEN** the signaling servers list renders a server with a country
- **THEN** that country's flag is displayed for the server

### Requirement: Portal signaling server load

The system SHALL persist each portal signaling server's `load` as an
integer from 0 to 100 defaulting to 0, and SHALL reject values outside
that range. The system SHALL provide an operation that sets a server's
`load`; that operation SHALL NOT be guarded by and SHALL NOT increment
`lock_version`, and SHALL append no event. The list SHALL offer no
control to edit `load`.

#### Scenario: Server created with zero load

- **WHEN** a portal signaling server is created
- **THEN** it is persisted with `load` 0

#### Scenario: Updating a server's load

- **WHEN** a server's `load` is set to a value from 0 to 100
- **THEN** the value is persisted and the server's `lock_version` is
  unchanged

#### Scenario: Out-of-range load rejected

- **WHEN** a server's `load` is set below 0 or above 100
- **THEN** the update is rejected with a validation error and the
  stored `load` is unchanged

#### Scenario: Load update is not stale-checked

- **WHEN** a server's `load` is set from a copy of the record loaded
  before another update already committed
- **THEN** the `load` update succeeds and the other fields keep their
  persisted values

#### Scenario: Load update emits no event

- **WHEN** a server's `load` is set
- **THEN** no event is stored for that mutation

#### Scenario: Load is read-only in the list

- **WHEN** the signaling servers list renders
- **THEN** each server's `load` is displayed and no edit affordance for
  `load` is offered

### Requirement: Portal signaling servers list

An authenticated portal admin SHALL be able to open a page at
`/signaling-server-admin/signaling-servers` listing every portal
signaling server with its name, host, country flag, description, load,
and assigned applications. Unauthenticated visitors SHALL be redirected
to the portal sign-in page.

#### Scenario: Viewing the signaling servers list

- **WHEN** an authenticated portal admin opens
  `/signaling-server-admin/signaling-servers`
- **THEN** every portal signaling server is shown with its name, host,
  country flag, description, its load as a progress bar with the
  numeric percentage, and its assigned applications

#### Scenario: Unauthenticated visitor redirected

- **WHEN** a visitor without a portal admin session opens
  `/signaling-server-admin/signaling-servers`
- **THEN** they are redirected to the portal sign-in page

### Requirement: Portal signaling server management

An authenticated portal admin SHALL be able to add and edit portal
signaling servers from the list page. The new signaling server form
SHALL require a `name` and a `host`. Each editable field — name,
description, and country — SHALL be edited through its own modal opened
from the row. Validation errors SHALL be shown inline. Signaling
servers SHALL NOT be removable: the page SHALL offer no delete action
and the system SHALL provide no operation that deletes a signaling
server record.

#### Scenario: Adding a signaling server

- **WHEN** a portal admin submits the new signaling server form with
  valid data
- **THEN** the server is created and shown in the list

#### Scenario: Adding a signaling server without a host

- **WHEN** a portal admin submits the new signaling server form with a
  blank host
- **THEN** the form is re-rendered with an inline validation error on
  the host field and no server is created

#### Scenario: Editing a signaling server

- **WHEN** a portal admin opens a field's edit modal, changes the
  value, and saves
- **THEN** only that field's stored value is updated

#### Scenario: No delete affordance

- **WHEN** the signaling servers list renders
- **THEN** no remove or delete control is offered for any server

#### Scenario: Invalid form shows errors

- **WHEN** a portal admin submits the signaling server form or a field
  edit modal with invalid data
- **THEN** the form or modal is re-rendered with inline validation
  errors

### Requirement: Application assignment

The system SHALL record a many-to-many assignment between portal
signaling servers and applications. An authenticated portal admin SHALL
be able to assign and unassign applications to a signaling server from
a dedicated assign view where toggling an application's checkbox
persists the change immediately, and SHALL see each server's assigned
applications in the list. Deleting an application or a signaling server
SHALL remove its assignments.

#### Scenario: Assigning applications

- **WHEN** a portal admin checks an application's checkbox in a
  server's assign view
- **THEN** that application is assigned to the server without any
  further action

#### Scenario: Unassigning an application

- **WHEN** a portal admin unchecks an assigned application's checkbox
  in a server's assign view
- **THEN** that assignment is removed without any further action

#### Scenario: Same server in multiple applications

- **WHEN** a portal admin assigns the same signaling server to several
  applications
- **THEN** the server appears as assigned in each of those applications

#### Scenario: Assigned applications shown in list

- **WHEN** the signaling servers list renders a server with assigned
  applications
- **THEN** the names of its assigned applications are displayed

#### Scenario: Deleted application removes assignment

- **WHEN** an application assigned to signaling servers is deleted
- **THEN** its assignments are removed and the servers remain

### Requirement: Filter signaling servers by application

The portal signaling servers list SHALL offer a filter limiting the
list to servers assigned to a chosen application, including an option
for all servers and an option for servers with no assigned application.
The filter control SHALL offer a search field filtering the application
options.

#### Scenario: Filtering by an application

- **WHEN** a portal admin picks an application in the filter
- **THEN** only signaling servers assigned to that application are
  listed

#### Scenario: Filtering to unassigned servers

- **WHEN** a portal admin picks the unassigned option in the filter
- **THEN** only signaling servers with no assigned application are
  listed

#### Scenario: Clearing the filter

- **WHEN** a portal admin picks the all-servers option in the filter
- **THEN** every portal signaling server is listed again

#### Scenario: Searching the filter applications

- **WHEN** a portal admin types in the filter's search field
- **THEN** only applications matching the search text are offered for
  selection

### Requirement: Responsive signaling servers page

The portal signaling servers page SHALL be usable on mobile, tablet,
and desktop viewports. Its data table SHALL scroll horizontally inside
its container rather than overflowing the page.

#### Scenario: Mobile viewport

- **WHEN** a portal admin opens the signaling servers page on a narrow
  viewport
- **THEN** the page layout adapts and the table scrolls horizontally
  within its container

#### Scenario: Assign view on mobile

- **WHEN** a portal admin opens a server's assign view on a narrow
  viewport
- **THEN** the assign view remains usable and applications can be
  selected

### Requirement: Event emitted on signaling server creation

Creating a portal signaling server SHALL append a
`SignalingServerAdded` to the event store in the same database
transaction as the server's insert. The event SHALL carry the created
server's `id` as its `stream_id` and `id`, plus its `name`,
`description`, `host`, `country`, `settings`, and `lock_version`
values.

#### Scenario: Creation appends an added event

- **WHEN** a portal signaling server is created
- **THEN** exactly one `SignalingServerAdded` is stored with the new
  server's `id` as its `stream_id`, as the first event on that stream

#### Scenario: Event carries the created server's values

- **WHEN** a stored `SignalingServerAdded` is read back
- **THEN** it contains the created server's `id` as both `stream_id`
  and `id`, plus its `name`, `description`, `host`, `country`,
  `settings`, and `lock_version` of 1

#### Scenario: Server and event are atomic

- **WHEN** the event append fails while a server is being created
- **THEN** the server is not persisted

### Requirement: Event emitted on signaling server field edits

Renaming a portal signaling server SHALL append a
`SignalingServerRenamed`, editing its description a
`SignalingServerDescriptionUpdated`, and editing its country a
`SignalingServerCountryUpdated`, each in the same transaction as the
field update. Each event SHALL carry the server's `id` as its
`stream_id` and `id`, the updated field's new value, and the
incremented `lock_version`.

#### Scenario: Renaming emits a renamed event

- **WHEN** a portal signaling server is renamed
- **THEN** a `SignalingServerRenamed` is stored on the server's stream
  carrying the new `name` and the incremented `lock_version`

#### Scenario: Description edit emits an updated event

- **WHEN** a portal signaling server's description is edited
- **THEN** a `SignalingServerDescriptionUpdated` is stored on the
  server's stream carrying the new `description` and the incremented
  `lock_version`

#### Scenario: Country edit emits an updated event

- **WHEN** a portal signaling server's country is edited
- **THEN** a `SignalingServerCountryUpdated` is stored on the server's
  stream carrying the new `country` and the incremented `lock_version`

#### Scenario: Field edit and event are atomic

- **WHEN** the event append fails while a server's field is being
  edited
- **THEN** the field update is not persisted

### Requirement: Signaling server assignment events

Assigning an application to a portal signaling server SHALL append a
`SignalingServerAssignedToApplication`, and unassigning SHALL append a
`SignalingServerUnassignedFromApplication`, each in the same
transaction as the assignment change. The assignment SHALL increment
the server's `lock_version`, and each event SHALL carry the server's
`id` as `stream_id` and `id`, the `application_id` involved, and the
incremented `lock_version`.

#### Scenario: Assigning an application emits an assigned event

- **WHEN** an application is assigned to a portal signaling server
- **THEN** a `SignalingServerAssignedToApplication` is stored on the
  server's stream carrying that application's `application_id`

#### Scenario: Unassigning an application emits an unassigned event

- **WHEN** an application is unassigned from a portal signaling server
- **THEN** a `SignalingServerUnassignedFromApplication` is stored on
  the server's stream carrying that application's `application_id`

#### Scenario: Assignment increments the lock version

- **WHEN** an application is assigned to or unassigned from a server
  whose `lock_version` is N
- **THEN** the server's persisted `lock_version` becomes N + 1 and the
  stored event's `lock_version` is N + 1

#### Scenario: No-op assignment still emits

- **WHEN** an already-assigned application is assigned again, or an
  application that is not assigned is unassigned
- **THEN** the matching assignment event is still stored

### Requirement: Load updates and failed mutations emit no event

Setting a portal signaling server's `load` SHALL append no event. A
failed mutation SHALL store no event and leave the record unchanged.

#### Scenario: Load update emits no event

- **WHEN** a portal signaling server's `load` is set
- **THEN** no event is stored for that mutation

#### Scenario: Failed mutation records no event

- **WHEN** a signaling server mutation fails, for example a validation
  error or a stale `lock_version`
- **THEN** no event is stored for that mutation and the server record
  is unchanged

### Requirement: Signaling server row actions menu

Each row of the portal signaling servers list SHALL offer an actions
menu containing an "Assign applications" item and an "API Keys" item.

#### Scenario: Opening the row actions menu

- **WHEN** a portal admin activates a server row's actions menu
- **THEN** the menu offers an "Assign applications" item and an
  "API Keys" item

#### Scenario: Opening the assign view from the menu

- **WHEN** a portal admin activates "Assign applications" in a server's
  actions menu
- **THEN** that server's assign view opens

#### Scenario: Opening a server's API keys from the menu

- **WHEN** a portal admin activates "API Keys" in a server's actions
  menu
- **THEN** they are taken to the signaling server API keys page
  filtered to that server
