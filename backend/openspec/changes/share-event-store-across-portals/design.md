# Design

## Context

`StreamServerAdminPortal` owns the app's only event store
(`lib/video_conference/stream_server_admin_portal/event_store.ex` +
`event_store/`): an append-only `events` table keyed by an
auto-increment `seq`, a `streams` table tracking a per-stream `version`
counter (including the reserved `$all` global counter), an
`event_listeners` table holding durable per-listener cursors/status,
and a poll-based `ListenerRunner` per listener under a
`ListenersSupervisor` DynamicSupervisor.

`SignalingServerAdminPortal` currently ships admin authentication only —
its repo (`priv/signaling_server_admin_portal_repo`) has no event
tables. See proposal.md for motivation.

Key facts that shape the approach:

- `EventStore.append/1,2` is already repo-agnostic: it builds
  `Ecto.Multi` ops and `Multi.run` receives the repo from the caller's
  transaction. Only `get_events/2`, `resume_listener/1`, and the
  runner's cursor writes touch `Repo` directly.
- All call sites go through the portal-namespaced module
  (`StreamServerAdminPortal.EventStore.append(...)`), so keeping that
  module name preserves every existing call site.
- Stored data never references the schema modules: `payload` encodes
  *domain event* structs (`ApplicationWasAdded`, ...), `event_type`
  stores their module names, `event_listeners.name` stores declared
  strings. Renaming `Event`/`Stream`/`ListenerState` is data-safe.

## Goals / Non-Goals

**Goals:**

- One `VideoConference.EventStore` kernel implementing all store and
  listener logic, consumed by per-portal `use` wrappers.
- Each portal keeps a distinct `Portal.EventStore` module and a
  distinct `Portal.EventStore.ListenersSupervisor` DynamicSupervisor
  registered under its own name, reading its own app-env config key.
- The signaling portal gains working event-store tables and wiring.
- Zero behavioral change for the stream portal (same API, same tables,
  same supervision shape).

**Non-Goals:**

- No domain events or listeners for the signaling portal — this change
  delivers infrastructure only; entities arrive in later changes.
- No changes to `stream-server-event-store` /
  `stream-server-event-listeners` observable behavior, hence no deltas
  to those specs.
- No cross-portal event bus or shared listener registry — portals stay
  deliberately isolated.
- No data migration for the stream portal database.

## Decisions

### Shared kernel via a `use` macro (the `Ecto.Repo` pattern)

`VideoConference.EventStore` hosts the implementation; each portal
declares:

```elixir
defmodule VideoConference.SignalingServerAdminPortal.EventStore do
  use VideoConference.EventStore,
    repo: VideoConference.SignalingServerAdminPortal.Repo,
    config: :signaling_server_admin_portal
end
```

The macro binds `{repo, config_key, supervisor}` into a
`__event_store__/0` config the shared implementation consumes, and
generates the public API (`append/1,2`, `get_events/2`,
`resume_listener/1`, `decode_payload/1`) delegating to it. This mirrors
how `use Ecto.Repo` bakes otp_app/adapter into a repo module.

**Alternatives considered:**

- *Verbatim copy per portal* — matches how the portals' auth layers were
  duplicated, but ~600 lines of identical infrastructure with two (soon
  more) consumers invites drift. Rejected: user chose DRY.
- *Explicit parameters* (`EventStore.get_events(Repo, names, seq)`) —
  drops the per-portal module identity that `resume_listener` and the
  supervisor need anyway, and churns existing call sites. Rejected.

### Per-portal `ListenersSupervisor`

Each portal gets a thin module:

```elixir
defmodule VideoConference.SignalingServerAdminPortal.EventStore.ListenersSupervisor do
  use VideoConference.EventStore.ListenersSupervisor,
    event_store: VideoConference.SignalingServerAdminPortal.EventStore
end
```

The macro emits `use DynamicSupervisor`, `start_link`, `init`, and the
shared `start_configured_listeners/0` + `configured_listener/1` logic
closing over that portal's event-store module (its repo and
`event_listeners`/`event_listener_poll_interval` config key).

**Alternative considered:** one global supervisor holding both portals'
runners — less code, but merges fault domains and makes
`resume_listener` need a portal lookup it doesn't naturally have.
Rejected in favor of isolation (confirmed by user).

### Listener option contract preserved verbatim

`use VideoConference.EventStore.Listener` accepts exactly the options
the stream portal macro accepts today — `name` (required, non-empty,
unique), `description` (default `""`), `events` (required, non-empty
list of event modules), `retries` (default 5), `backoff` (default
500 ms, doubling per attempt), `max_backoff` (default 30_000 ms) — with
the same validation and `__listener__/0` config shape. Writing a
listener for either portal is identical (confirmed by user).

### Runner name registration kept as today

`ListenerRunner.start_link` keeps `name: listener_module` registration
(confirmed by user, revising an earlier decision to drop it). Runners
stay addressable by listener module, which existing tests use for
liveness assertions via `Process.whereis/1`, and the registration keeps
its incidental dedup property — a config entry that starts the same
listener module twice fails `start_child` with
`{:already_started, pid}` rather than running two pollers on the same
cursor row. Listener modules are per-portal namespaced, so a
cross-portal name clash is not a practical concern; if one ever occurs
it fails loudly at boot.

### Shared schemas, per-portal tables

`Event`, `Stream`, `ListenerState` move to
`VideoConference.EventStore.*` unchanged — Ecto schemas are
repo-agnostic; table names (`events`, `streams`, `event_listeners`)
stay the same in each portal's database. Domain event modules stay in
their portal's context (`<context>/events/`, flat namespace, past
tense) — they are domain language, not infrastructure.

### One migration for the signaling portal

A single migration in `priv/signaling_server_admin_portal_repo/
migrations/` creates `events`, `streams` (seeding `$all` with `id: 0`,
`version: 0`), and `event_listeners` — the stream portal needed three
migrations only because the design evolved over time; a fresh database
creates the final shape at once. The table definitions live in a
shared `VideoConference.EventStore.Migration` module the portal
migration delegates `up`/`down` to, so the next portal reuses the same
schema with a two-line wrapper instead of copying the DDL.

### Config per portal

```elixir
config :video_conference, :signaling_server_admin_portal,
  event_listeners: [],
  event_listener_poll_interval: 1_000   # 10 in test.exs
```

The `:config` option of `use VideoConference.EventStore` names the
app-env key; each portal's listeners and poll interval stay
independent.

## Risks / Trade-offs

- **`Multi` repo blindness** → `append` writes to whatever repo runs the
  transaction; appending a signaling event inside a stream-portal
  transaction would land rows in the wrong DB (true today as well).
  Mitigate by convention: context modules only merge appends into their
  own repo's transactions; documented in the skill recipe.
- **Two duplicated codebases converge** → extraction touches a working
  subsystem; mitigate by keeping the portal module names/API identical
  so all existing stream-portal tests continue to exercise the real
  path, plus new signaling tests prove the second binding.
- **Runner registration is global** → `name: listener_module` is unique
  per listener module, so configuring the *same* module under both
  portals would fail `start_child` at boot. Acceptable: listeners are
  per-portal domain modules, and the failure is loud, not silent.
- **`binary_to_term` payload decoding** → unchanged; event module
  renames still orphan stored rows (pre-existing invariant, unaffected
  by this refactor).
- **Future third portal** → pays only two thin `use` modules, one
  migration, and a config block — the intended payoff.

## Migration Plan

1. Land the shared kernel and convert the stream portal to thin `use`
   wrappers — stream portal tables/data untouched; existing tests
   verify parity.
2. Add the signaling portal's `EventStore`/`ListenersSupervisor`
   wrappers, migration, config, and supervision wiring; run
   `dotenv -e .env mix ecto.setup` equivalent for its repo.
3. Rollback is a revert — no data migrations to unwind on either
   database.

## Open Questions

None blocking. (The `add-event-store-event` skill doc is updated as
part of this change to describe the shared kernel and both portals.)
