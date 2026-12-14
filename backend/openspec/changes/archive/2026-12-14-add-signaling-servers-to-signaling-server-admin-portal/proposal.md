# Proposal

## Why

The signaling server admin portal currently manages only the applications
allowed to use each signaling channel. There is no registry of the physical
signaling servers themselves, so operators cannot track which servers exist,
where they run, or which applications they serve. The stream server admin
portal already solves this exact problem with its `/stream-servers` registry —
the signaling portal needs the same capability, adapted to its own
conventions.

## What Changes

- Adds a signaling server registry to the signaling server admin portal:
  a `signaling_servers` table (UUID id, `name`, `description`, unique
  required immutable `host`, optional `country` ISO alpha-2 code, `settings`
  map, `load` 0–100, `lock_version`) and a `SignalingServers` context in the
  portal's dedicated repo.
- Adds a many-to-many assignment between signaling servers and the portal's
  applications through a `signaling_server_applications` join table.
- Adds a `SignalingServersLive` page at
  `/signaling-server-admin/signaling-servers` (plus `/new` and `/:id/assign`
  live actions and their `/signaling-server-admin`-prefixed mirror routes),
  mirroring `StreamServersLive`: list with name, host, country flag,
  description, load, and assigned applications; per-field edit modals; an
  application filter dropdown; a create form; and a checkbox assign view.
  Servers are not removable — no delete affordance and no delete operation,
  matching the non-removable rule applied to stream servers.
- Adds a "Signaling servers" link to the portal sidebar between Dashboard
  and Applications.
- Records a domain event on every mutation via the portal's
  `EventStore` — `SignalingServerAdded`, `SignalingServerRenamed`,
  `SignalingServerDescriptionUpdated`, `SignalingServerCountryUpdated`,
  `SignalingServerAssignedToApplication`, and
  `SignalingServerUnassignedFromApplication` — following this portal's
  convention of emitting an event per mutation (the stream portal only
  emits on create/assign/unassign). `load` updates remain silent and
  unguarded, as volatile telemetry.

## Capabilities

### New Capabilities

- `signaling-server-directory`: the signaling server admin portal's
  registry of physical signaling servers and their assignment to
  applications — record shape and validations, optimistic concurrency,
  volatile load, the management list page, and application assignment.

### Modified Capabilities

- `signaling-server-admin-portal`: the portal navigation requirement gains
  a "Signaling servers" sidebar link between Dashboard and Applications.

## Impact

- **Migration**: new migration in
  `priv/signaling_server_admin_portal_repo/migrations/` creating
  `signaling_servers` and `signaling_server_applications`.
- **Code**: new `SignalingServerAdminPortal.SignalingServers` context,
  `SignalingServer` and `SignalingServerApplication` schemas, six event
  modules, and `SignalingServersLive`; touches the portal router and
  `admin_components.ex` sidebar.
- **Shared code**: moves `Countries` from
  `VideoConference.StreamServers` to `VideoConference.Countries` — the
  catalog is already used by the main app (`SharedLink`, `PhoneCall`)
  and is now shared by both portals; existing callers re-alias, no
  behavior changes. Reuses `VideoConferenceWeb.DropdownComponent` as-is.
- **Out of scope**: signaling server API keys (`ssak_`-style credentials and
  an API pipeline) are a likely follow-up, not part of this change.
