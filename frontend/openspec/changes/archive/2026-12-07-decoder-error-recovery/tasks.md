# Tasks

## 1. Recovery state and config retention

- [x] 1.1 In `VideoChunkDecoder` (`src/videoDecoder.js`), store `this.lastConfig` in `configure()` and add `maxRecoveries` (default 5, constructor option) plus `consecutiveRecoveries` counter. Verify via `videoDecoder.test.js`: new instance exposes `maxRecoveries === 5` and `consecutiveRecoveries === 0`.
- [x] 1.2 Keep the `error()` callback logging once per error; ensure `reset()` clears `lastConfig`, `consecutiveRecoveries`, `resync`, and `droppedCount` so a reset stage never resurrects. Verify via test: after `reset()`, recovery state is cleared.

## 2. Lazy recovery in `process()`

- [x] 2.1 When `this.decoder?.state === 'closed'` and `lastConfig` exists and `consecutiveRecoveries < maxRecoveries`: call `configure(lastConfig)`, set `resync = true`, increment `consecutiveRecoveries`, then continue evaluating the current chunk under the new decoder. Verify via test: closed decoder + keyframe chunk → new decoder `configure`d, keyframe decoded, `resync` cleared.
- [x] 2.2 A delta chunk that witnesses the dead decoder is dropped under resync after reconfigure. Verify via test: closed decoder + delta chunk → recovery ran, delta not decoded, `resync === true`.
- [x] 2.3 When `decoder === null` (never configured or after `reset()`) or the breaker is exhausted: drop the chunk, increment `droppedCount`, do NOT create a decoder. Verify via tests: chunk processed with `decoder === null` → dropped and counted, no decoder created; chunk after `reset()` during pending recovery → no decoder created.

## 3. Circuit breaker

- [x] 3.1 Stop recovering once `consecutiveRecoveries` reaches `maxRecoveries`; log once at error level and keep dropping+counting chunks. Verify via test: decoder that closes again after each of N recoveries → exactly `maxRecoveries` reconfigures happen, then chunks are only dropped.
- [x] 3.2 Reset `consecutiveRecoveries` to 0 when the decoder's `output` callback emits a frame. Verify via test: recovery followed by an emitted frame → counter returns to 0.

## 4. Observability and submission-failure handling

- [x] 4.1 Replace the per-chunk `console.log('decoder is not configured')` with a counted drop (`droppedCount++`) plus a single log on transition into the dead state. Verify via test: processing multiple chunks while unconfigured logs at most once and counts each drop.
- [x] 4.2 In the `decode()` catch (`decode submit failed`), increment `droppedCount`; rely on the next `process()` call to recover if the decoder ended up `closed`. Verify via test: `decode()` throwing with decoder left `closed` → next chunk triggers recovery.

## 5. AudioChunkDecoder recovery

- [x] 5.1 In `AudioChunkDecoder` (`src/audioDecoder.js`), store `this.lastConfig` in `configure()`, add `maxRecoveries` (default 5, constructor option) and `consecutiveRecoveries`, mirroring the video decoder. Verify via `audioDecoder.test.js`: new instance exposes the defaults.
- [x] 5.2 In `AudioChunkDecoder.process()`, when `decoder?.state === 'closed'` and `lastConfig` exists and the breaker allows: `configure(lastConfig)`, increment `consecutiveRecoveries`, then re-evaluate the current chunk — submitted normally, no resync. Verify via test: closed decoder + chunk → reconfigured and chunk submitted without waiting for a keyframe.
- [x] 5.3 When `decoder === null` (init pending or after `reset()`) or breaker exhausted: drop + count, no resurrection — `reset()` must also clear `lastConfig` and `consecutiveRecoveries`. Keep the `configured` flag consistent with the rebuilt decoder. Verify via tests covering both cases.
- [x] 5.4 Reset `consecutiveRecoveries` on `output()` emitting `AudioData`; apply the same counted-drop / log-once pattern as video. Verify via test: recovery followed by emitted `AudioData` → counter returns to 0.

## 6. ConferenceParticipantManager first-chunk fix

- [x] 6.1 In `src/conferenceCall/conferenceParticipantManager.js`, change `.play(videoChunk)` to `.playVideo(videoChunk)` in `playVideo()`'s add-branch. Verify: first video chunk for a new participant reaches `RemoteUserPlayer.playVideo` without a TypeError (unit test or manual smoke via a two-participant call).

## 7. Integration verification

- [x] 7.1 Run `npm test` — all existing and new tests pass.

## Workflow follow-up

- Archive the change after the project's review requirements are satisfied.
- Verify the archived result.
