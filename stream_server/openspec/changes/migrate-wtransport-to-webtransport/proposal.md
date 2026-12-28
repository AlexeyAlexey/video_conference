# Proposal

## Why

The server currently depends on `wtransport` pulled from a git repository —
an Elixir wrapper around the Rust `wtransport` crate via a Rustler NIF. That
means every build needs a Rust toolchain (both Dockerfiles install rustup and
cargo), the dependency is unpinned to a released version, and the NIF layer is
a crash domain outside the BEAM. The `webtransport` Hex package
(`benoitc/erlang-webtransport`) provides the same WebTransport-over-HTTP/3
server in pure Erlang on top of the `quic` and `h2` packages, with broader
draft compatibility (draft-02, draft-07, draft-15, and draft-17 in `auto`
mode).

## What Changes

- **Dependency swap** (**BREAKING** for build/deploy): replace
  `{:wtransport, git: "https://github.com/bugnano/wtransport-elixir.git"}`
  with `{:webtransport, "~> 0.5"}` in `mix.exs`; `rustler` leaves the tree
  transitively.
- **Handler consolidation**: `StreamServer.ConnectionHandler` +
  `StreamServer.StreamHandler` merge into a single
  `StreamServer.WebtransportHandler` module implementing the
  `:webtransport_handler` behaviour (one callback-driven state machine per
  session instead of one GenServer per connection plus one per stream).
- **New listener wrapper**: `StreamServer.WebtransportListener` GenServer
  child that calls `:webtransport.start_listener/2` and monitors the
  listener process, replacing `{Wtransport.Supervisor, options}` in the
  application tree.
- **Origin acceptance**: `origin_check/2` implemented to accept every
  request — the library default rejects browser clients (any `origin`
  header) with 403; JWT auth remains the gate.
- **Session establishment**: JWT extraction and verification move from
  `handle_session/1` into `init/3`; auth logic
  (`AuthUserConnection.auth/1`, claims derivation, room namespacing) is
  unchanged.
- **Participant-left signalling**: `terminate/2` publishes the
  `participant_left` room event for `stream_type == "event"` sessions on
  every terminate reason except bare `normal` — both deliberate closes
  and abrupt connection loss surface as `{closed, _, _}`, matching the
  old error-path-only behaviour.
- **Config**: `host` string env value is parsed to an `ip` tuple
  (`"0.0.0.0"` -> `{0, 0, 0, 0}`, hostnames resolved via `:inet`);
  `transport: :h3` is fixed; `log_network_data` option is dropped.
- **Tests**: `Wtransport.*` struct mocks replaced by request maps, integer
  stream ids, and returned-action assertions.
- **Build**: rustup/cargo removed from `Dockerfile` and
  `Dockerfile.deb12`.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

None — this is a transport-layer refactor with no spec-level behavior
change. The existing `connection-auth` spec's requirements (kid-based key
resolution, portal fetch, signature verification, claim derivation,
rejection of invalid tokens) are all preserved verbatim. The change opts
out of spec deltas via `skip_specs: true` in `.openspec.yaml`.

## Impact

- **Code**: `lib/stream_server/application.ex`,
  `lib/stream_server/connection_handler.ex` (removed),
  `lib/stream_server/stream_handler.ex` (removed),
  `lib/stream_server/session_parameters.ex` (reworked to parse the
  `init/3` request map), new `lib/stream_server/webtransport_handler.ex`
  and `lib/stream_server/webtransport_listener.ex`,
  `config/runtime.exs`, `mix.exs`/`mix.lock`.
- **Tests**: `test/support/stream_mock.ex`,
  `test/support/connection_session_mock.ex`,
  `test/lib/stream_server/stream_handler_test.exs`,
  `test/lib/stream_server/connection_handler_test.exs` — rewritten against
  the new callback shapes.
- **Dependencies**: removes `wtransport` (git) and transitively `rustler`,
  `typed_struct` if unused elsewhere; adds `webtransport`, `quic`, `h2`
  (Hex, rebar3 builds).
- **Build/deploy**: both Dockerfiles drop the Rust toolchain install; a
  rebar3 toolchain is needed to compile the Erlang deps (Mix bootstraps
  it).
- **Behaviour**: unchanged from the client's perspective — the
  draft-02-speaking browser WebTransport API is accepted by the
  listener's default `auto` compat mode.
- **Risk**: `quic` is a young pure-Erlang QUIC stack; throughput/CPU for
  media fanout should be validated under load before production rollout.
