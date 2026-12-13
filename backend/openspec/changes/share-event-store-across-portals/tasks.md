# Tasks

## 1. Shared event-store kernel

- [x] 1.1 Create `lib/video_conference/event_store/{event,stream,listener_state}.ex` as `VideoConference.EventStore.{Event,Stream,ListenerState}` schemas (same fields and table names `events`/`streams`/`event_listeners`); verify `mix compile` succeeds
- [x] 1.2 Create `lib/video_conference/event_store.ex`: `__using__` macro binding `{repo, config_key, supervisor}` into a `__event_store__/0` config, generating `append/1,2`, `get_events/2`, `resume_listener/1`, `decode_payload/1` delegating to shared implementations; verify `mix compile` succeeds
- [x] 1.3 Create `lib/video_conference/event_store/listener.ex` — the `Listener` behaviour and `use` macro moved from the stream portal (behaviour module renamed, `__config__/1` validation unchanged); verify `mix compile` succeeds
- [x] 1.4 Create `lib/video_conference/event_store/listener_runner.ex` — shared GenServer parameterized by `{store_module, listener_module}`; `start_link` keeps `name: listener_module` registration as today; cursor writes and `get_events` go through the store's config (repo, poll interval); verify `mix compile` succeeds
- [x] 1.5 Create `lib/video_conference/event_store/listeners_supervisor.ex` — shared DynamicSupervisor logic plus `use` macro that emits a per-portal supervisor (`start_link`, `init`, `start_configured_listeners/0`, `configured_listener/1`); verify `mix compile` succeeds

## 2. Stream portal adopts the kernel

- [x] 2.1 Reduce `lib/video_conference/stream_server_admin_portal/event_store.ex` to `use VideoConference.EventStore, repo: VideoConference.StreamServerAdminPortal.Repo, config: :stream_server_admin_portal`, and `event_store/listeners_supervisor.ex` to `use VideoConference.EventStore.ListenersSupervisor, event_store: ...`; delete the moved `event_store/{event,stream,listener_state,listener,listener_runner}.ex` files; verify `mix compile` succeeds and `StreamServerAdminPortal.EventStore.append/1` still returns an `Ecto.Multi`
- [x] 2.2 Repoint test listener modules in `test/lib/video_conference/stream_server_admin_portal/event_store/` from `use StreamServerAdminPortal.EventStore.Listener` to `use VideoConference.EventStore.Listener` (`Process.whereis(ListenerModule)` liveness assertions keep working since runner registration is unchanged); verify `dotenv -e .env.test mix test test/lib/video_conference/stream_server_admin_portal` passes
- [x] 2.3 Search for stale references to `StreamServerAdminPortal.EventStore.{Event,Stream,ListenerState,Listener,ListenerRunner}` and repoint them to the shared namespace; verify `rg "StreamServerAdminPortal.EventStore.(Event|Stream|ListenerState|Listener|ListenerRunner)" lib test` returns only the two thin wrapper files and contexts

## 3. Signaling portal adopts the kernel

- [x] 3.1 Create `lib/video_conference/signaling_server_admin_portal/event_store.ex` (`use VideoConference.EventStore, repo: VideoConference.SignalingServerAdminPortal.Repo, config: :signaling_server_admin_portal`) and `event_store/listeners_supervisor.ex` (`use VideoConference.EventStore.ListenersSupervisor, event_store: VideoConference.SignalingServerAdminPortal.EventStore`); verify `mix compile` succeeds
- [x] 3.2 Create migration `priv/signaling_server_admin_portal_repo/migrations/<timestamp>_create_event_store.exs` creating `events` (`seq` PK, unique `[:stream_id, :version]` index), `streams` (unique `stream_id` index, seeds `$all` with `id: 0`, `version: 0`), and `event_listeners` (unique `name` index); verify the signaling repo's migrations run and the three tables exist with the seeded `$all` row in both dev and test databases
- [x] 3.3 Add `config :video_conference, :signaling_server_admin_portal, event_listeners: [], event_listener_poll_interval: 1_000` to `config/config.exs` and `event_listener_poll_interval: 10` to `config/test.exs`; verify `Application.get_env(:video_conference, :signaling_server_admin_portal)` returns the block
- [x] 3.4 Add `VideoConference.SignalingServerAdminPortal.EventStore.ListenersSupervisor` to `application.ex` children after `SignalingServerAdminPortal.Repo`, and call its `start_configured_listeners/0` alongside the stream portal's; verify `dotenv -e .env mix phx.server` boots and `Process.whereis(VideoConference.SignalingServerAdminPortal.EventStore.ListenersSupervisor)` returns a pid
- [x] 3.5 Add `test/lib/video_conference/signaling_server_admin_portal/event_store_test.exs` covering append/stream versions/`$all`/reserved-stream rejection/retrieval against `SignalingServerAdminPortal.Repo`, plus a listener-runner test asserting a test listener under the signaling supervisor receives a signaling-portal event and advances its cursor; verify `dotenv -e .env.test mix test test/lib/video_conference/signaling_server_admin_portal` passes

## 4. Docs and final verification

- [x] 4.1 Update `.devin/skills/add-event-store-event/SKILL.md` to describe the shared `VideoConference.EventStore` kernel, the per-portal `use` wrappers, both portals' `events/` directories, and drop the claim that the store exists only in `StreamServerAdminPortal`; verify the recipe's file paths match the new layout
- [x] 4.2 Run `dotenv -e .env.test mix precommit`; verify compile (warnings as errors), format, and the full test suite complete clean
