# Proposal

## Why

The signaling server admin portal needs an event store so that future domain mutations (signaling server instances, keys, and related entities) can be recorded as durable, replayable domain events — the same mechanism the stream server admin portal already uses to propagate configuration changes to its managed servers. Today the event store implementation lives entirely inside `StreamServerAdminPortal`. Portalling it in verbatim would create a second copy of ~600 lines of infrastructure; instead, the store should be extracted into a shared kernel both portals consume, so the abstraction is proven by two consumers from day one and each portal still owns its own database, configuration, and listener lifecycle.

## What Changes

- Extract `VideoConference.StreamServerAdminPortal.EventStore` and its `event_store/` machinery into a shared `VideoConference.EventStore` kernel: append/get/resume logic, the `Event`/`Stream`/`ListenerState` schemas, the `Listener` behaviour and `use` macro, `ListenerRunner`, and the `ListenersSupervisor` implementation.
- The kernel exposes a `use VideoConference.EventStore` macro (repo + config key baked in, following the `Ecto.Repo` pattern) so each portal keeps a thin `VideoConference.<Portal>.EventStore` module with the same public API as today — no call-site changes in `Applications`/`StreamServers` contexts.
- Each portal gets its own `EventStore.ListenersSupervisor` — a thin `use VideoConference.EventStore.ListenersSupervisor, event_store: ...` module registered under its own name, reading its own `event_listeners`/`event_listener_poll_interval` config key. Listener runner processes keep their `name: listener_module` registration as today, preserving the incidental dedup against starting the same listener module twice.
- The signaling server admin portal adopts the shared kernel: `SignalingServerAdminPortal.EventStore` + `EventStore.ListenersSupervisor` wrappers, a migration creating `events`/`streams`/`event_listeners` tables (with the seeded `$all` stream) in its dedicated database, `config :video_conference, :signaling_server_admin_portal` entries, and supervision-tree wiring in `application.ex`.
- No stored data changes: event payloads encode domain event structs and `event_type` records domain module names, none of which are renamed; stream portal tables and rows are untouched.

## Capabilities

### New Capabilities

- `signaling-server-event-store`: Append-only, seq-ordered domain event storage in the signaling server admin portal database — per-stream versioning, the reserved `$all` global counter, `term_to_binary` payloads, transactional append via `Ecto.Multi`, and cursor-based retrieval.
- `signaling-server-event-listeners`: Supervised listeners for the signaling portal event store — declared name/description/event subscriptions, durable per-listener `last_seen_seq` cursor, at-least-once delivery with retry/backoff, durable `failed` status, and resume.

### Modified Capabilities

<!-- The stream portal's spec-level behavior is unchanged: same API, same semantics,
     same tables. The extraction relocates implementation only, which is captured
     in design.md rather than as spec deltas. -->

## Impact

- **New shared code**: `lib/video_conference/event_store.ex` and `lib/video_conference/event_store/*.ex`.
- **Refactored**: `lib/video_conference/stream_server_admin_portal/event_store.ex` + `event_store/` reduced to thin `use` wrappers; schemas and runner/listener implementations move to the shared namespace.
- **New portal code**: `lib/video_conference/signaling_server_admin_portal/event_store.ex`, `event_store/listeners_supervisor.ex`, and one migration under `priv/signaling_server_admin_portal_repo/migrations/`.
- **Config**: `config/config.exs` and `config/test.exs` gain `config :video_conference, :signaling_server_admin_portal` blocks.
- **Supervision**: `lib/video_conference/application.ex` adds the signaling listeners supervisor and its `start_configured_listeners/0` call.
- **Tests**: stream portal event store tests repoint to the shared `Listener` macro; new signaling-side tests verify wiring and tables.
- **Docs**: `.devin/skills/add-event-store-event/SKILL.md` updated — the recipe currently claims the store exists only in `StreamServerAdminPortal`.
