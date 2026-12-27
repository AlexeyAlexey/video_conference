# Tasks

## 1. Serialized, backpressured write pump

- [x] 1.1 Replace per-`write()` `#pumpWriter()` spawning with a `pumping` flag so only one drain loop runs at a time; verify with a Vitest case asserting write order and a single in-flight write
- [x] 1.2 In the pump loop, `await writer.ready` before each `writer.write(data)` so chunks are handed off only when `desiredSize > 0`; verify a fake writer that reports `desiredSize <= 0` delays writes until writable
- [x] 1.3 Keep `writerQueue` (CircularQueue, drop-oldest) as the only pending-chunk bound; verify overflow drops the oldest chunk and enqueue order is preserved

## 2. Stall detection and session monitoring

- [x] 2.1 Wrap `writer.ready` and `writer.write(data)` in `Promise.race` against a stall timer (`opts.writeStallTimeoutMs`, default 5000); on timeout call `#reconnect`; verify a never-settling write triggers reconnect via fake timers
- [x] 2.2 Attach `this.streamServer.closed.then/catch` after `connect()` resolves; on unexpected settle (not `disconnected`, not `reconnecting`) initiate `#reconnect`; verify `closed` rejection triggers reconnect and post-`disconnect()` settle does not
- [x] 2.3 Reclassify `STOP_SENDING` write errors as session failure → `#reconnect` instead of permanent `disconnected`; verify a STOP_SENDING write error leads to `connect()` being retried

## 3. Reconnect semantics

- [x] 3.1 Implement exponential backoff with jitter in `#reconnect` (base 1 s, doubling, cap 30 s, +0–25% jitter, max 10 attempts then `disconnected = true`); verify delay progression and give-up behavior with fake timers
- [x] 3.2 Clear `this.disconnected = false` at `connect()` entry and reset reconnect counters on successful connect; verify a previously disconnected transport accepts writes after reconnect
- [x] 3.3 Empty `writerQueue` when the session is replaced; verify queued chunks from the dead session are not written to the new stream
- [x] 3.4 Fix `isConnected()` to return `this.connected`; verify by assertion in the reconnect test

## 4. Read-loop recovery

- [x] 4.1 In `reader()`, treat `done` as session failure (call `#reconnect`, then continue the loop so the new `streamReader` is consumed); verify a `done` read triggers reconnect and subsequent reads come from the new session
- [x] 4.2 Guard reconnect/re-entrancy in `reader()` so a `disconnect()` still exits the loop permanently; verify `disconnect()` mid-read terminates the loop
- [x] 4.3 Confirm `startAudioReading()`/`startVideoReading()` in `conferenceCall.js` need no restart code; verify by reading the call sites and noting the loop resumes transparently

## 5. Integration check

- [x] 5.1 Run `npm test` (all Vitest suites pass) and `npx vitest run src/streamServer.test.js` for the new suite
- [ ] 5.2 Manual smoke: join a shared-link call on desktop Chrome, confirm remote participants hear audio (server `handle_data` health-check logs advance); then throttle/block the stream server briefly and confirm a reconnect log appears and audio recovers
