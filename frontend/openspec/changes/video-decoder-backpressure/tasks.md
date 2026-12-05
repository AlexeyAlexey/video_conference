# Tasks

## 1. CircularQueue drop-oldest

- [x] 1.1 Fix `CircularQueue.enqueue` overflow to advance `front` correctly (true drop-oldest preserving FIFO order) and return whether an overwrite occurred; verify `src/circularQueue.test.js` covers ordering and the report flag
- [x] 1.2 Add `circularQueue.test.js` covering: FIFO order, overflow discards oldest and reports `true`, no `null` slots after repeated overflow, `isEmpty`/`isFull` edge transitions; verify `npx vitest run src/circularQueue.test.js` passes

## 2. VideoChunkDecoder backpressure

- [x] 2.1 Add `maxDecodeQueue` constructor option (default 8), a `resync` flag, and a `droppedCount` counter; verify instances expose all three
- [x] 2.2 In `enqueue`, drop deltas while `resync` is active, admit keyframes through, and set `resync = true` when the queue reports an overwrite; verify a `videoDecoder.test.js` resync scenario (drop deltas until key) passes with a fake decoder
- [x] 2.3 In `process`, skip submission when `decodeQueueSize >= maxDecodeQueue` — deltas dropped with `resync = true`, keyframes still submitted and clearing `resync`; verify tests cover over-budget delta drop and over-budget key submission
- [x] 2.4 Clear `resync` and `droppedCount` in `reset()`; verify a test asserting both reset to initial values passes
- [x] 2.5 Guard the budget check so a decoder without `decodeQueueSize` support degrades to always-submit; verify the existing enqueue→decode path still works when the property is absent

## 3. AudioChunkDecoder backpressure

- [x] 3.1 Add `maxDecodeQueue` constructor option (default 20) and `droppedCount`; in `process`, skip `decode()` when `decodeQueueSize >= maxDecodeQueue` and increment the counter; verify `audioDecoder.test.js` covers the skip and that the next chunk under budget submits normally

## 4. Verification

- [x] 4.1 Run `npm test` and verify the full suite passes with the new decoder and queue tests
- [x] 4.2 Review `remoteUserPlayer.js` and `participant_player.js` call sites and verify no caller changes are required (public API unchanged)
