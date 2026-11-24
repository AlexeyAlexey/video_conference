# Design

## Context

`StreamServerPublicKey` is the public half of the JWT key pair whose
private half lives in `AdminPortal.StreamService.StreamServiceSigningKey`
— that schema already carries `algorithm` (same supported set, default
`RS256`) and `deleted_at` soft delete, so this change mostly ports
proven shapes across the portal boundary. The public-key endpoint
(`PublicKeyController.show`) serves remote stream servers; callers also
create keys through an API (out of scope here) that needs `external_id`
idempotency. Removal is currently `Multi.delete`; "Change app" is a
per-field mutation paired with `StreamServerPublicKeyWasMoved`. See
proposal.md for motivation.

## Goals / Non-Goals

**Goals:**

- Persist `algorithm`, `external_id`, and `deleted_at` on
  `stream_server_public_keys` with the partial unique index
  `(application_id, external_id)` where both are live.
- Idempotent create keyed on `external_id`; soft delete for removal;
  `application_id` immutable end to end.
- `WasAdded` event and the public-key API response carry the new
  fields consumers need (`algorithm`, `external_id`).

**Non-Goals:**

- The REST endpoint that creates keys with `external_id` — only the
  schema/context support lands.
- Rendering `external_id` anywhere in the admin UI.
- Migrating or cleaning up already-stored `WasMoved` event payloads.

## Decisions

### Migration

One migration on the portal repo adds `algorithm :string, null: false,
default: "RS256"` (the default backfills existing rows in one step —
SQLite rewrites the table for `ADD COLUMN ... NOT NULL DEFAULT`, which
is fine at this data size), `external_id :binary_id` (nullable), and
`deleted_at :utc_datetime_usec` (nullable), plus:

```elixir
create unique_index(:stream_server_public_keys,
        [:application_id, :external_id],
        where: "external_id IS NOT NULL AND deleted_at IS NULL")
```

The `deleted_at IS NULL` clause is what frees an `external_id` for
reuse after removal — a hard requirement, not a nicety.

### Schema and changesets

`StreamServerPublicKey` gains the three fields and a
`supported_algorithms/0` backed by the same `@algorithms` map
`StreamServiceSigningKey` holds (duplicated, not shared — the two
portals do not import each other; the set is small and stable). The
insert changeset casts `algorithm` + `external_id`, validates
inclusion of `algorithm`, and adds
`unique_constraint(:external_id, name: <partial index name>)` so a
race-losing insert reports a changeset error instead of crashing.
`application_changeset` is deleted; a `delete_changeset` (sets
`deleted_at`, `optimistic_lock`) mirrors the signing-key shape. No
update changeset casts `algorithm`, `external_id`, or
`application_id`, which is what makes them immutable.

### Idempotent create

`create_stream_server_public_key/1`:

```
attrs has external_id? ----no----> normal Multi insert + WasAdded
        |
       yes
        v
lookup live key by (application_id, external_id)
        |
   +----+----+
   |         |
 found    not found
   |         |
   v         v
{:ok,    normal Multi insert + WasAdded
existing}   |
            v
   unique_constraint violation? --yes--> re-fetch, {:ok, existing}
```

Two layers: a read-before-write for the common case, the partial
index + `unique_constraint` for the race. The idempotent hit returns
`{:ok, existing}` with no event — callers can't distinguish
created-vs-returned, which is acceptable since the API that would map
200-vs-201 is out of scope; if it later needs the distinction, a
`{:ok, key, :created | :existing}` tuple is a small context change.

### Soft delete

`remove_stream_server_public_key/1` switches `Multi.delete` to
`Multi.update` with `delete_changeset` (same transaction shape, still
appends `WasRemoved` — now carrying the *incremented* `lock_version`
since the write is an update). `list_stream_server_public_keys/1`,
`get_stream_server_public_key!/1`, and
`get_enabled_stream_server_public_key/2` all gain
`where: is_nil(k.deleted_at)`.

### Removing move + WasMoved

Delete `StreamServerPublicKeyWasMoved`, the
`move_stream_server_public_key_to_application/2` context function, the
`application_changeset`, and the LiveView's "Change app" menu item,
`:change_app` modal, `change_app_picked` handler, and menu width
accommodations. Already-stored `WasMoved` payloads become undecodable
dead rows — same accepted trade-off as the event rename change.

### Event and API payloads

`StreamServerPublicKeyWasAdded` gains `algorithm` and `external_id`
fields read off the inserted struct. `PublicKeyController.show` adds
`algorithm: key.algorithm` to its JSON map.

### LiveView

The add modal gains an algorithm field using the shared
`DropdownComponent` (never a native `<select>` — the Chrome mobile
detached-popup bug), with `RS256` preselected and an
`on_change` → `{:algorithm_picked, alg}` round-trip, cloned from
`StreamServiceSigningKeysLive`. The table gains an `algorithm`
column.

## Risks / Trade-offs

- Two portals each owning an `@algorithms` map → they can drift. →
  Acceptable: the sets must match JWT `alg` names, not each other's
  internals; a comment on each map points at its sibling.
- Read-before-write idempotency has an inherent TOCTOU window → the
  partial unique index is the real guarantee; the read just avoids
  relying on exception flow for the common case.
- Soft-deleted rows keep accumulating → consistent with the rest of
  the portal's soft-delete direction; no purge job in scope.
- `WasAdded` events already stored lack `algorithm`/`external_id` →
  `defstruct` defaults them to `nil` on decode; consumers must
  tolerate nil (dev data anyway).
