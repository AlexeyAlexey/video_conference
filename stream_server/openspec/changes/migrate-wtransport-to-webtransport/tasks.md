# Tasks

## 1. Dependencies & Configuration

- [x] 1.1 Replace `{:wtransport, git: "..."}` with `{:webtransport, "~> 0.5"}` in `mix.exs`, run `mix deps.unlock wtransport rustler && mix deps.get`, and verify `mix deps` shows `webtransport`, `quic`, `h2` and no `wtransport`/`rustler`
- [x] 1.2 Rework `config/runtime.exs` to build listener opts `%{transport: :h3, port:, certfile:, keyfile:, ip: parsed_host, handler: StreamServer.WebtransportHandler}` with `HOST` parsed via `:inet.parse_address/1` then `:inet.gethostbyname/1`, and verify `mix compile` resolves the config (env vars present via `dotenv -e .env`)

## 2. Session Parameter Parsing

- [x] 2.1 Change `SessionParameters.parse/1` to accept the `init/3` request map (`%{path: binary()}`) or path binary instead of `%Wtransport.Session{}`, preserving query-param decoding, and verify its callers/tests compile

## 3. Listener Supervision

- [x] 3.1 Add `StreamServer.WebtransportListener` GenServer: `init` calls `:webtransport.start_listener(name, opts)` + `Process.monitor/1`, `handle_info(:DOWN)` stops non-normal, `terminate` calls `:webtransport.stop_listener(name)`; verify it starts under iex with env vars set
- [x] 3.2 Replace `{Wtransport.Supervisor, options}` with `{StreamServer.WebtransportListener, options}` in `application.ex` and verify `dotenv -e .env iex -S mix` boots the tree with the listener bound (e.g. `:webtransport.listeners()` shows the name)

## 4. Unified Session Handler

- [x] 4.1 Create `StreamServer.WebtransportHandler` implementing `init/3` (SessionParameters -> AuthUserConnection -> `{ok, state}`/`{error, reason}`) and `origin_check/2` returning `accept`, plus `PubSub.subscribe` in `init`; verify a valid-JWT session is accepted and a bad token is refused via `handle_info`-free unit calls
- [x] 4.2 Implement `handle_stream/4` (per-stream `package_handler` state keyed by stream id, `Package.expand_with/4`, `PubSub.publish({:room_stream, self(), data})` for audio/video, no-op for event) and verify existing package-handler tests pass against the new signature
- [x] 4.3 Implement `handle_info({:room_stream, from, data})` returning `[{send, sid, data}]` actions for tracked streams with `from != self()` suppression, `handle_datagram/2` echo via `{send_datagram, data}` action, and `handle_stream_closed/3` dropping the stream entry; verify with direct-callback unit tests
- [x] 4.4 Implement `terminate/2` publishing `participant_left` for `stream_type == "event"` on any reason except bare `normal` (connection loss and deliberate close both arrive as `{closed, _, _}`), and `handle_action_failed/3` logging; verify terminate-reason coverage in tests
- [x] 4.5 Delete `connection_handler.ex` and `stream_handler.ex`, remove `log_network_data`/other dead config, and verify `mix compile --warnings-as-errors` is clean

## 5. Tests

- [x] 5.1 Rewrite `test/support/stream_mock.ex` and `connection_session_mock.ex` for the new shapes (request map, integer stream ids) and verify support files compile
- [x] 5.2 Port `connection_handler_test.exs` to `init/3`/`origin_check` assertions and `stream_handler_test.exs` to `handle_stream`/`handle_info` action assertions; verify `dotenv -e .env.test mix test` is fully green

## 6. Build & Verification

- [x] 6.1 Remove rustup/cargo install and cargo PATH from `Dockerfile` and `Dockerfile.deb12`, ensure rebar3 is available for the Erlang deps (add `mix local.rebar --force` if the base image lacks it), and verify `mix deps.compile` succeeds in the builder image
- [x] 6.2 Update `AGENTS.md`/`README.md` references (`Wtransport.*` modules, Rust toolchain, command table) and verify no stale `wtransport` mentions remain outside the OpenSpec archive
- [x] 6.3 Full verification: `mix compile --warnings-as-errors`, `dotenv -e .env.test mix test`, and a manual smoke test with the JS client (connect, broadcast, datagram echo, disconnect -> `participant_left`)

## Workflow follow-up

- Validate media fanout throughput/CPU under load before production rollout (`quic` is pure Erlang).
- Tune `max_data`/`max_send_buffer` listener opts if `send_buffer_full` is observed.
- Archive the change after the project's review requirements are satisfied.
