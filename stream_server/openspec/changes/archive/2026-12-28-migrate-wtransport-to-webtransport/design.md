# Design

## Context

The old stack: `Wtransport.Supervisor` (DynamicSupervisor) hosts
`Wtransport.Runtime`, a GenServer driving a Rust NIF (`wtransport` crate
via rustler). Incoming sessions spawn a `StreamServer.ConnectionHandler`
GenServer (`handle_session` -> JWT auth -> conn state); each incoming
stream spawns a `StreamServer.StreamHandler` GenServer under the dynamic
supervisor, receiving a copy of the conn state.

The new stack: `webtransport` (benoitc/erlang-webtransport, Hex `~> 0.5`,
Erlang/OTP 27+) is pure Erlang over `quic` + `h2`. `webtransport:start_listener/2`
spawns a registered **unlinked** listener process. Each session is one
`webtransport_session` `gen_statem` that invokes a single
`webtransport_handler` callback module for everything: `init/3`,
`handle_stream/4`, `handle_stream_fin/4`, `handle_datagram/2`,
`handle_stream_closed/3`, `handle_info/2`, `origin_check/2`,
`terminate/2`. Streams are integer IDs inside session state, not
processes. See proposal.md for motivation.

## Goals / Non-Goals

**Goals:**
- Replace the transport library with no client-visible behavior change
  (browser WebTransport clients keep connecting; auth, room broadcast,
  datagram echo, and `participant_left` semantics preserved).
- Keep the listener inside the OTP supervision tree with restart
  semantics equivalent to today.
- Drop the Rust toolchain from build images.

**Non-Goals:**
- HTTP/2 WebTransport (`transport: :h2`) — h3 only.
- Origin allowlisting — `origin_check` accepts everything; JWT is the gate.
- Changes to auth logic, PubSub topics, package encoding, or the JS client.
- Performance tuning beyond documented listener opts (validated separately).

## Decisions

### 1. One merged handler module: `StreamServer.WebtransportHandler`

Implements `:webtransport_handler`. The two `Wtransport.*` behaviours
collapse into it because the library routes all per-session events to one
module. Session state:

```elixir
%{
  session: pid(),                    # session pid for API calls (never inside callbacks)
  room_id: String.t(),               # namespaced "application_id/room_id"
  application_id: String.t(),
  participant_id: integer(),
  stream_type: String.t(),           # "audio" | "video" | "event"
  custom_params: map(),
  streams: %{integer() => %{type: :bidi | :uni,
                           package_handler: %{buffer: binary(),
                                              leftover_bytes: non_neg_integer()}}}
}
```

Per-stream `package_handler` buffers move from per-process state into the
`streams` map keyed by stream ID.

*Alternative considered:* keep two modules mirroring the old split —
rejected; the behaviour delivers all callbacks to one module, so a split
would only add a dispatch layer.

### 2. Listener wrapper: `StreamServer.WebtransportListener` GenServer

`start_listener/2` returns an unlinked, registered pid — unlike
`Wtransport.Supervisor` it cannot be a supervisor child directly. The
wrapper GenServer:

- in `init`: calls `:webtransport.start_listener(@name, opts)`, then
  `Process.monitor(pid)`;
- on `{:DOWN, ref, :process, ^pid, reason}`: stops with a non-normal
  reason so the supervisor restarts the wrapper (which retries
  `start_listener`);
- in `terminate`: calls `:webtransport.stop_listener(@name)` so a
  supervisor shutdown also releases the port.

*Alternative considered:* call `start_listener` once in
`Application.start/2` unsupervised — rejected: no restart on listener
death and no orderly cleanup.

### 3. `origin_check/2` returns `accept`

The library default rejects any request carrying an `origin` header with
403; browsers always send one, which would break the JS client outright.
User decision: accept everything — the JWT in `init/3` remains the only
gate.

### 4. Auth moves into `init/3`

`init(Session, %{path: path} = _req, _opts)` ->
`SessionParameters.parse(path)` -> `AuthUserConnection.auth(token)` ->
`{ok, state}` on success, `{error, reason}` to refuse the CONNECT.
`SessionParameters.parse/1` is reworked to accept the request map (or
path binary) instead of `%Wtransport.Session{}`; auth internals,
namespacing (`application_id <> "/" <> room_id`), and error paths are
unchanged.

### 5. Session-scoped PubSub subscription in `init`

`PubSub.subscribe(self(), room_id)` runs inside `init/3` (the session
process), replacing per-stream subscription in `handle_stream`. The
library has **no stream-opened callback** — `handle_stream/4` fires on
first data — so subscribing per stream is impossible, and one
subscription per session is strictly better than N per session.

Room messages arrive in `handle_info({:room_stream, from, data})`:
`from != self()` suppresses self-echo (same check, now session pid vs
stream pid), and the handler returns `{send, sid, data}` actions for
every tracked stream.

### 6. Actions only inside callbacks — the deadlock rule

`webtransport:send/3`, `send_datagram/2`, `open_stream/2` etc. are
`gen_statem` calls; calling them from inside a callback deadlocks on
self. All sends therefore happen as returned actions
(`{send, Sid, Data}`, `{send_datagram, Data}`). Imperative calls are only
allowed from *other* processes (none needed today).

### 7. Stream lifecycle mapping

- `handle_stream(Sid, bidi, data, state)` — first call for a `Sid`
  registers `streams[Sid]`; data goes through `Package.expand_with/4`
  keyed per `Sid`, then `PubSub.publish(room_id, {:room_stream, self(), parsed})`.
- `stream_type == "event"` sessions keep the existing no-op data path.
- `handle_stream_closed(Sid, _reason, state)` — drop `streams[Sid]`,
  return `{ok, state}`. This matches old behaviour where stream-close
  only stopped that stream's process, never the connection.
- `handle_datagram(data, state)` — `{ok, state, [{send_datagram, data}]}`
  (echo preserved).
- `handle_stream_fin/4` — not exported; falls back to `handle_stream/4`,
  which is correct for the append-and-parse buffer model.

### 8. `participant_left` on any non-`normal` reason

`terminate/2` publishes the encoded `participant_left` package to the
room for `stream_type == "event"` sessions on every reason except bare
`normal`. Verified against `webtransport_session.erl`: the library
terminates sessions with `normal` (clean local end / finished drain),
`{closed, Code, Msg}` for **both** deliberate peer `WT_CLOSE_SESSION`
and abrupt connection death (the h3 conn monitor `DOWN` maps to
`{closed, 0, "connection closed"}`), `{shutdown, {session_error |
connection_error, _}}`, and `{connection_error, _}` — `{error, _}` only
appears for handler-initiated stops, so an `{error, _}`-only rule would
be dead code for every real disconnect. Firing on non-`normal` matches
the old `handle_error` "connection closed" trigger.

### 9. `HOST` string -> `ip` tuple parsing

`config/runtime.exs` keeps `HOST`/`PORT`/`SSL_*` env vars. The listener
opts builder converts `host`:

- `:inet.parse_address/1` (charlist) succeeds -> use the tuple;
- fails -> `:inet.gethostbyname(host)` -> first `h_addr` from
  `h_addr_list` (handles `localhost`, IPv4, IPv6);
- resolution failure -> raise at boot (same fail-fast as today).

`transport` is fixed to `:h3`; `certfile`/`keyfile` pass through;
`log_network_data` is dropped.

### 10. Dependency pin

`{:webtransport, "~> 0.5"}` (>= 0.5.16 available, < 0.6.0). Brings `quic`
and `h2` as Hex deps built by rebar3; both Dockerfiles drop the
rustup/cargo install and the `.cargo` PATH entry.

## Risks / Trade-offs

- **Pure-Erlang QUIC throughput** → `quic` costs more CPU per packet than
  the Rust stack; validate media fanout under load before production.
  Tuning knobs exist (`max_data`, `max_send_buffer`, `max_streams_*`).
- **No stream-opened notification** → a client that opens a stream purely
  to receive (never sends, never closes) is invisible to the handler and
  gets no broadcasts. Today's JS client sends media on its streams, so
  the first `handle_stream` reveals them; document the assumption.
- **Serialized per-session processing** → one mailbox handles all streams
  of a session vs one process per stream before. With ~1 stream per
  session (one session per `stream_type`) this is negligible.
- **`send_buffer_full` on slow peers** → video bursts can exceed the 4 MB
  default; surfaced as `{error, send_buffer_full}` send failures via
  `handle_action_failed/3`. Tune `max_send_buffer` if observed.
- **Unlinked library processes** → listener and routers are `spawn`ed not
  linked; the wrapper monitor is the mitigation for listener death.
- **`terminate` reason fidelity** → `{closed, _, _}` covers deliberate
  `WT_CLOSE_SESSION` *and* abrupt connection death — the library does
  not distinguish them, so a deliberate leave also broadcasts
  `participant_left`. That matches the old error-path semantics (any
  close fired it); monitor `participant_left` delivery in staging.
- **rebar3 toolchain** → rebar3-built Hex deps need `mix local.rebar`
  (or the preinstalled rebar3 in hexpm images) in the Docker build.

## Migration Plan

1. Swap the dep (`mix.exs`), `mix deps.get`/`deps.unlock wtransport rustler`.
2. Add `StreamServer.WebtransportHandler` +
   `StreamServer.WebtransportListener`; rewire `application.ex` and
   `config/runtime.exs`; remove `connection_handler.ex`,
   `stream_handler.ex`.
3. Rewrite `SessionParameters` and the test mocks/tests against the new
   callback signatures (assert returned action tuples).
4. Remove Rust toolchain from both Dockerfiles.
5. Verify: `dotenv -e .env.test mix test`, then manual smoke test with the
   JS client (connect audio/video/event sessions, room broadcast,
   datagram echo, disconnect -> `participant_left`).
6. Rollback: revert the branch — the change is a single atomic dep swap.

## Open Questions

- Under sustained video bitrates, do `max_data`/`max_send_buffer`
  defaults hold? (Load-test follow-up; listener opts already exposed.)
