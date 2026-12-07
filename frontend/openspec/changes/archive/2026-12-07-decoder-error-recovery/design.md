# Design

## Context

`VideoChunkDecoder` (`src/videoDecoder.js`) and `AudioChunkDecoder` (`src/audioDecoder.js`) wrap WebCodecs decoders. Per the WebCodecs spec, a decode error invokes the `error` callback and transitions the decoder to `state: 'closed'` — permanently. Both `process()` implementations guard on `state === 'configured'`, so a closed decoder turns every subsequent chunk into a silent drop while input keeps flowing. Neither class retains its config, and there is no path back to `configured` after an error.

## Goals / Non-Goals

**Goals:**

- Self-healing recovery fully encapsulated inside each decoder class; no caller changes required.
- Recovery is lazy: triggered by the next `process()` call that observes the dead decoder, not eagerly inside `error()`.
- Video recovery resynchronizes via the existing resync-on-keyframe mechanism — no new resync logic. Audio recovery needs no resync — Opus frames decode independently.
- Bounded recovery: a circuit breaker prevents configure→error→configure hot loops on persistently broken streams.
- Fix the `ConferenceParticipantManager` `.play()` typo that discards a new participant's first chunk — a known trigger for the failure this change recovers from.

**Non-Goals:**

- Output-side stall (`writer.write()` pending forever → unclosed VideoFrames → `decodeQueueSize` pinned ≥ `maxDecodeQueue`). Different mechanism, same frozen symptom; it never produces a decoder error so this change cannot see it. Separate change.
- Escalation to UI or `eventDispatcher` on breaker-trip. Logging only for now.
- Buffering chunks that arrive before first `configure()` completes (the startup race). Mitigated indirectly: resync after recovery waits for the next keyframe instead of submitting a broken delta.
- Re-running `AudioChunkDecoder.init()` during audio recovery. The `AudioContext` and `AudioWorkletNode` outlive the `AudioDecoder` and are only torn down by `reset()`, which also nulls the decoder — so a dead decoder always implies a live output node.

## Decisions

### `state === 'closed'` is the recovery marker — no separate flag

`'closed'` is reachable only via `error()` in production: the `close()` calls inside `configure()` and `reset()` are synchronous and replaced/nulled within the same tick, so `process()` can never observe a deliberately closed decoder. `decoder === null` therefore means "never configured or reset" and must NOT resurrect — resurrection after `reset()` would undo intentional teardown. This holds for both classes: `AudioChunkDecoder.reset()` also nulls the decoder (and tears down the `AudioContext`), so the same discriminator applies.

Alternative considered: a `needsRecovery` flag set in `error()`. Redundant — the state already encodes it. `error()` still logs and can bump an error counter for observability, but the decision to recover is made purely from observed state.

### Lazy recovery in `process()`

Recovery happens on the next dequeued chunk rather than inside `error()`:

- One code path owns decoder lifecycle; `process()` is already the state checkpoint in both classes.
- Delay is one chunk interval (~33ms for video, ~20ms per Opus frame for audio) — irrelevant against the ~2s keyframe cadence the video resync gate imposes anyway.
- No reentrancy hazard from reconfiguring inside an async callback mid-`_pump()`.

Alternative considered: eager `configure()` inside `error()`. Rejected — second mutation path, no meaningful latency win.

### Recovery = `configure(lastConfig)`; video adds `resync = true`

`configure()` already knows how to tear down and rebuild. Recovery stores `lastConfig` at `configure()` time and reuses it verbatim:

- **Video**: `configure()` closes the old decoder, builds a new `VideoDecoder`, and in internal-writer mode a fresh `MediaStreamTrackGenerator` + `srcObject` swap. Setting `resync = true` after reconfigure reuses the existing invariant — only keyframes pass — which is exactly what a fresh decoder needs (first submitted chunk must be `type: 'key'`).
- **Audio**: `configure()` closes the old `AudioDecoder` and builds a new one; the `AudioContext` and `AudioWorkletNode` persist (they're created in `init()`, torn down only in `reset()`), and the `output` callback resolves `self.node` dynamically, so recovered audio routes to the same worklet. No resync — Opus frames are independently decodable.

### The witness chunk is re-evaluated, not dropped

After reconfiguring, `process()` continues evaluating the same chunk:

- **Video**: a delta falls into the resync gate and is dropped; a keyframe is submitted and clears resync. Dropping a witness keyframe would cost up to ~2 extra frozen seconds (keyInterval 60 @ 30fps) for free.
- **Audio**: the chunk is submitted normally — no keyframe wait at all.

### Circuit breaker: consecutive failures, reset on emitted output

`consecutiveRecoveries` increments per recovery; when it reaches `maxRecoveries` (default 5) the stage stays dead, drops chunks, and logs once. The counter resets only when the decoder's `output` callback emits decoded output (a `VideoFrame` / `AudioData`) — submission alone is not proof of health (a broken stream can accept chunks and error on each one; resetting on submission would let the breaker never trip). Reset happens lazily in `output()`, no timers needed.

### Observability without console spam

- Chunks dropped while no configured decoder exists increment `droppedCount` (existing counter; spec updated to cover this case).
- State transitions log once (entering recovery, breaker trip) instead of per-chunk logging — chunks arrive ~30/s for video, ~50/s for audio.
- `consecutiveRecoveries` remains readable for debugging, like `droppedCount`.

## Risks / Trade-offs

- Recovery rebuilds the `MediaStreamTrackGenerator` → `srcObject` reassignment → possible one-frame flicker → acceptable; the alternative (frozen video) is worse.
- Frames emitted by the old decoder's `output` callback after reconfigure write into the *new* writer (`self.writer` is looked up at emit time) → at most one out-of-order frame; both paths close the frame correctly. Accepted. Same shape for audio: a straggler `AudioData` posts to the persistent worklet node and closes normally.
- Breaker exhaustion is still a permanent freeze — but an honest, logged one. Mitigation: breaker trip logs at `error` level; UI escalation listed as future work.
- If `configure()` was never called successfully (`lastConfig` absent) or `externalWritable` was used, `configure(lastConfig)` still runs correctly — `lastConfig` is only consumed if it exists; recovery is skipped when there is no config to re-apply.
- `AudioChunkDecoder` also tracks a `configured` flag alongside `decoder.state`; recovery must keep it consistent with the rebuilt decoder's actual state (it reflects whether `configure()` completed, not whether the decoder is still alive).

## Open Questions

None blocking. Candidate defaults: `maxRecoveries = 5`.
