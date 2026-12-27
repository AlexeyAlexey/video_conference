# Design

## Context

`StreamServer` (`src/streamServer.js`) wraps a `WebTransport` session with one bidirectional stream per media type (audio, video). The write path today: `write()` → `CircularQueue` → a fresh `#pumpWriter()` per call → `await writer.write(data)`. There is no backpressure check, no write timeout, no `transport.closed` monitoring, and `disconnected` is never cleared by `connect()`. `reader()` loops forever, `break`s silently on `done`, and calls `#reconnect` on errors. The reconnect delay is a fixed 2 s (AGENTS.md describes exponential backoff with jitter + max 10 attempts — that behavior does not exist in the code; this change makes the doc true).

## Goals / Non-Goals

**Goals:**
- A transport stall or dead session is detected within a bounded time and recovered by reconnect.
- Writes are ordered, serialized, and bounded in flight.
- Reconnect restores full read/write function without caller intervention.
- `AGENTS.md`'s documented backoff behavior is implemented, not just described.

**Non-Goals:**
- Server-side `Stream.send` blocking fix (separate repo, separate change).
- Switching audio to datagrams (documented follow-up if the Chromium stream-write bug outlives this fix).
- Protocol/framing changes (`'M','S'` frames unchanged).
- Heartbeat/keepalive messages over the stream (no app-level ping exists today; stall detection covers the write path which is where the mobile failure manifests).

## Decisions

### Single pump loop guarded by a `pumping` flag

Replace per-`write()` `#pumpWriter()` spawning with one loop: `write()` enqueues and calls `#pumpWriter()`, which returns immediately if `pumping` is already true. The loop drains the queue until empty, then clears the flag. Ordering is guaranteed trivially; in-flight writes are bounded to one.

*Alternative considered:* keep concurrent pumps but bound them — rejected: concurrent `writer.write()` calls from multiple pumps can interleave frame order and provide no backpressure benefit.

### Backpressure via `writer.ready`

Before each `writer.write(data)`, `await writer.ready`. `ready` fulfills only when `desiredSize > 0`, so chunks are handed to the transport only as fast as it can buffer them. This both prevents unbounded local queueing and gives us a second observable stall point.

*Alternative considered:* polling `writer.desiredSize` — `ready` is the same signal without a poll loop.

### Stall detection via `Promise.race` with a timeout

Wrap both `writer.ready` and `writer.write(data)` in a race against a stall timer (`opts.writeStallTimeoutMs`, default 5000 ms — conservative for mobile; 20 ms audio cadence means any single write taking > 5 s is a dead transport). On timeout → `#reconnect("write stall")` → `_cleanup()` calls `streamServer.close()`, which rejects all pending writes/reads on the dead session, so nothing leaks.

*Why this catches the Android bug:* in Chromium bug 473215415 both `ready` and `write()` can wedge while the session looks open — whichever one is hit first trips the timer, and a new session gets a fresh QUIC connection.

### Session monitoring via `transport.closed`

After `connect()` resolves, attach `this.streamServer.closed.then(...).catch(...)` — on unexpected settle (not `disconnected`, not `reconnecting`) → `#reconnect`. This covers the zombie-session case where writes would otherwise buffer forever (NAT rebinding, path death). `.closed` fulfilling normally after `disconnect()` or `_cleanup()` must not trigger reconnect — guard on `disconnected`.

*Alternative considered:* relying on write/read errors only — insufficient: a zombie session can accept writes indefinitely without erroring.

### `disconnected` reserved for explicit teardown; `connect()` clears it

`disconnect()` (user-initiated) sets `disconnected = true` — terminal, suppresses reconnect and writes permanently. `connect()` sets `disconnected = false` at entry so a session that previously hit a terminal error can be revived. Terminal stream errors like `STOP_SENDING` are reclassified: they are session failures → `#reconnect`, not a permanent `disconnected` mark (the server may legitimately stop one stream; a new session is the only way back and the bounded backoff prevents a hot loop).

### Reconnect: real exponential backoff with jitter, bounded attempts

`#reconnect` tracks `reconnectAttempts`/`reconnectDelay`: base 1 s, doubling each attempt, capped at 30 s, plus 0–25% jitter — matching the values AGENTS.md already documents. Max 10 attempts → then mark `disconnected = true` and log (no infinite reconnect storm). Counters reset on successful `connect()`.

### Queue cleared on session replacement

`_cleanup()` (or the reconnect path) empties `writerQueue`. Stale audio/video chunks from a dead session are worthless for live media and writing them to the new stream would inject seconds-old media; seq counters continue increasing so the server sees a clean gap.

*Alternative considered:* flush the queue into the new session — rejected, burst of stale media on every reconnect.

### Reader recovery stays in `reader()`'s loop

On `done` or a read error (while not `disconnected`): `await #reconnect(...)`, then continue the `while` loop — the next iteration awaits the *new* `streamReader.promise` (re-created in `connect()`) and reads the new session's stream. Callers (`startAudioReading`, `startVideoReading`) need no restart logic. `done` is treated as failure because the server never half-closes mid-call.

### Testability: stub `globalThis.WebTransport` in Vitest

`connect()` instantiates `new WebTransport(uri, opts)` directly, so tests stub `globalThis.WebTransport` (`vi.stubGlobal`) with a fake exposing `ready`, `closed`, `createBidirectionalStream` returning fake `WritableStream`/`ReadableStream`, and `close()`. That covers pump serialization, backpressure waits, stall-timeout → reconnect, `closed` → reconnect, flag reset, and queue-drop behaviors in `streamServer.test.js` (Vitest, colocated per convention).

## Risks / Trade-offs

- [Stall timeout too aggressive on very slow links] → default 5 s is far above healthy write times; tunable via `opts`.
- [A pending `writer.write` that lost the race resolves later into the dead session] → harmless: `_cleanup()` already closed it; the chunk is dropped either way.
- [Reconnect drops ~queue-size (15) of newest chunks plus everything produced during backoff] → intended for live media; decoder/resync behavior on gaps already exists in `media-decoding`.
- [`writer.ready`/`write` wedges at session level such that `closed` never settles either] → covered: the stall timer fires regardless of `closed`.
- [Rebound backoff still fails permanently (server down)] → after max attempts the transport marks `disconnected`; `write()` no-ops; callers keep running without unbounded retry storms.

## Migration Plan

Frontend-only change; no API, protocol, or stored-state changes. Ship by deploying the frontend. Rollback = revert `streamServer.js` (and `conferenceCall.js` if touched).

## Open Questions

- Whether the stall timeout should differ per stream type (audio 5 s vs video, larger chunks) — start uniform, tune with real-device logs (the new remote logger already forwards `console.*` to the backend).
- If the Chromium bug wedges writes again after reconnects in a loop, whether datagram transport is needed — out of scope, revisit if field logs show repeated stall-reconnect cycles.
