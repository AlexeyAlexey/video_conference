# Design

## Context

`SignalingServerAdminPortal` already has the infrastructure this feature
needs: a dedicated SQLite repo, the shared
`VideoConference.EventStore` bound to `:signaling_server_admin_portal`,
admin auth with `current_scope`, a sidebar layout, and a router with the
`/signaling-server-admin`-prefixed mirror routes LiveView mount
resolution requires. What it lacks is any domain entity.

`StreamServerAdminPortal.Applications` is the reference implementation:
context + `Application` schema + per-mutation domain events +
`ApplicationsLive` (index/new, rename and description modals, enabled
toggle). The requested scope is the applications slice only, plus a new
`channel_name` field.

## Goals / Non-Goals

**Goals:**

- Reproduce the stream-server applications UX and persistence semantics
  in the signaling portal, with `channel_name` added.
- Keep event semantics identical (same-transaction append,
  `lock_version` snapshots) so portal event listeners see the same
  shape.

**Non-Goals:**

- API keys, public keys, connection-info, or any `/api` endpoints.
- Seeded/default applications.
- Editing `channel_name` or deleting applications.
- Any change to the stream server admin portal or the sibling
  `signaling_server` app.

## Decisions

### Trimmed port, same naming under the signaling namespace

New modules mirror the reference one-for-one under
`VideoConference.SignalingServerAdminPortal.Applications`:

- `Applications` context: `list_applications/1`, `get_application!/1`,
  `create_application/1`, `rename_application/2`,
  `edit_application_description/2`, `enable_application/1`,
  `disable_application/1`, `change_application/2`. All mutations through
  `Ecto.Multi` + `EventStore.append` into the signaling repo.
- `Applications.Application` schema: `id` (binary_id), `name`,
  `description`, `enabled`, `channel_name`, `lock_version`, timestamps.
  `has_many` assocs for api keys/public keys are dropped — those schemas
  do not exist here.
- Event modules `ApplicationAdded` (adds `channel_name` to the
  snapshot), `ApplicationRenamed`,
  `ApplicationDescriptionUpdated`, `ApplicationEnabled`,
  `ApplicationDisabled` under `Applications.*` — the event store
  derives `event_type` from the module name, so the namespace keeps them
  distinct from the stream portal's same-named events automatically.
- `ApplicationsLive` under
  `VideoConferenceWeb.SignalingServerAdminPortal`, rendered in
  `<Layouts.signaling_server_admin>`.

*Alternative considered:* extracting a shared `Applications` context
used by both portals — rejected; the portals deliberately keep separate
databases and evolve independently (the same reason the event store was
made a shared *kernel* rather than a shared *context*).

### `channel_name`: string column + constant list, create-only cast

`channel_name` is a plain `:string` column with a module-level constant
on the schema:

```elixir
@channel_names ~w(shared_link_conference phone_call)
def channel_names, do: @channel_names
```

The create `changeset/2` casts and validates it
(`validate_required` + `validate_inclusion` against the constant). The
`name_changeset`, `description_changeset`, and `enabled_changeset` never
include it, so no update path exists — immutability is enforced at the
changeset boundary, the same trust level the stream portal applies to
all fields (all writes flow through the context).

*Alternatives considered:* an Ecto enum/custom type — unnecessary weight
for two values; a DB CHECK constraint on the allowed values — possible
but redundant with `validate_inclusion` and adds migration complexity
for a constant the app layer already owns.

### Human-friendly labels via an explicit map

The web-layer helper
`VideoConferenceWeb.SignalingServerAdminPortal.ApplicationHelpers`
exposes `channel_name_options/0` returning `[{label, value}]` pairs
ready for `DropdownComponent`, and `channel_name_label/1` for table
display — label rendering is presentation, not domain, so it lives
next to the portal LiveView while the schema keeps only
`channel_names/0` (needed by `validate_inclusion`):

```elixir
[{"Shared link conference", "shared_link_conference"},
 {"Phone call", "phone_call"}]
```

An explicit map rather than deriving labels by humanizing the constant —
cheap insurance if a future channel name does not humanize cleanly.

### DropdownComponent, not a native select

Per project convention the new-application form renders the channel
picker with `VideoConferenceWeb.DropdownComponent` (two static
`{label, value}` options, no search, no empty choice). It binds through
the form's hidden input, so `phx-change="validate"` and `phx-submit`
work unchanged.

### Routes follow the real + mirror pattern

Inside the existing `:signaling_server_admin` live_session:

```elixir
live "/applications", ApplicationsLive, :index
live "/applications/new", ApplicationsLive, :new
# mirror routes for route_info resolution:
live "/signaling-server-admin/applications", ApplicationsLive, :index
live "/signaling-server-admin/applications/new", ApplicationsLive, :new
```

The LV pushes patches to the public `/signaling-server-admin/...` paths;
the stripped routes serve dispatch.

### Migration creates the final table shape directly

One migration in `priv/signaling_server_admin_portal_repo/migrations`
creates `applications` with `channel_name` (null: false) and
`lock_version` (default 1, null: false) from the start, and **no**
unique index on `name` — the stream portal's history (add unique index,
then drop it) is collapsed into the end state.

### Pagination follows the stream portals' pattern

`list_applications/1` takes `:page`/`:per_page` and
`count_applications/1` returns the total, mirroring
`StreamServers.list_stream_servers/1`. The LiveView paginates at 20
rows, parses `?page=`, clamps out-of-range pages to the last page, and
renders the same prev/next pager as the other portal lists. Both keys
default to nil, so `list_applications()` without opts still returns
every application.

### Sidebar entry

`admin_components.ex` gains an "Applications" `hero-squares-2x2` link to
`/signaling-server-admin/applications` directly under Dashboard, no
sub-items.

## Risks / Trade-offs

- **`channel_name` immutability is convention, not enforcement** → all
  writes go through the context's changesets; a future editable need
  would add a changeset + update event deliberately, not accidentally.
- **Constant list can drift from the sibling signaling server's actual
  channels** → the list is the source of truth for what applications may
  bind to; adding a channel is a deliberate constant edit (and spec
  update), which is what we want.
- **Copy-paste divergence between the two portals** → accepted cost of
  isolation; the feature is small and the stream version is stable
  (non-removable apps, non-unique names are already its end state).

## Open Questions

None blocking. Later changes will decide how applications authenticate
(API keys) and what `channel_name` authorizes — both deliberately
deferred.
