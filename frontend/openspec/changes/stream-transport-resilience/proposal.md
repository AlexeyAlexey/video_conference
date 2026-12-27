# Proposal

## Why

On Chrome for Android, `StreamServer` can silently stop delivering audio (and video) to the stream server: `writer.write()` resolves (data queued locally) while packets never reach the server, and no error ever surfaces, so the connection looks healthy while media is dead. `writer.write()` resolution only means the chunk was accepted into a lower-level send queue — not that it was transmitted. This matches a known Chromium bug on Android (issues.chromium.org/issues/473215415) where `WritableStreamDefaultWriter.write()` fails silently, and it is also the signature of a zombie QUIC session after a mobile network transition (NAT rebinding, WiFi↔cellular switch, radio sleep). Today nothing watches `transport.closed`, write backpressure is never observed, a pending write can never time out, and a single `STOP_SENDING` permanently disables `write()` with only a `console.info`. Result: media dies silently on mobile and never recovers.

## What Changes

- Serialize the write path: a single pump loop instead of one `#pumpWriter()` invocation per `write()` call, so chunks are written in order and pending writes stay bounded.
- Respect stream backpressure: `await writer.ready` (observe `writer.desiredSize`) before each `writer.write()`.
- Stall detection: if a write (or `writer.ready`) does not settle within a configured timeout, treat the session as dead and trigger the existing reconnect path.
- Session lifecycle monitoring: attach a `transport.closed` handler so a dead/closed session triggers reconnect instead of silently swallowing writes.
- Fix state flags: `connect()` resets `disconnected` so a recovered session can write again; `isConnected()` returns the actual flag.
- Reader hardening: on a `done` (half-close) or read error, the read loop exits and the existing reconnect path runs; after a successful reconnect the reader is restarted by the caller's loop or by an explicit `reader` restart mechanism.
- Reconnect while streaming: keep the exponential-backoff-with-jitter strategy, ensure pending/queued writes are dropped on session replacement rather than written to a stale stream.

## Capabilities

### New Capabilities

- `stream-transport`: Reliable delivery and recovery of the WebTransport session used for media streams — session lifecycle (connect/monitor/close/reconnect), ordered backpressured writes with stall detection, and read-loop recovery semantics.

### Modified Capabilities

(none — `conference-signaling` and `media-decoding` requirements are unaffected; this change hardens the transport layer beneath them)

## Impact

- **Code**: `src/streamServer.js` (write pump, connect/reconnect, closed monitoring), `src/conferenceCall/conferenceCall.js` (reader restart after reconnect if needed). No protocol/framing changes — the server contract (`'M','S'` frames on the bidirectional stream) is unchanged.
- **Behavior**: writes may now be delayed by `writer.ready` backpressure (previously unbounded); a stalled session reconnects instead of hanging; reconnect drops stale queued chunks.
- **Out of scope**: server-side `stream_handler.ex` `Stream.send` blocking fix (separate project/repo); switching audio to WebTransport datagrams (documented as a possible follow-up if the Chromium stream-write bug persists); video-specific resync logic (owned by `media-decoding`).
- **Tests**: `*.test.js` colocated with `streamServer.js` per project convention (Vitest) for pump serialization, backpressure/stall handling, closed-session recovery, and flag reset.
