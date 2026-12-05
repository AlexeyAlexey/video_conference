# Proposal

## Why

`VideoChunkDecoder` and `AudioChunkDecoder` submit chunks to `decoder.decode()` with no bound on the decoder's internal queue. When the network delivers chunks faster than WebCodecs decodes them, `decodeQueueSize` grows without limit, so live video plays back seconds late — the opposite of the configured `optimizeForLatency` intent. Separately, `CircularQueue.enqueue` handles overflow by resetting `front` to `0`, which corrupts element ordering and can dequeue `null` slots, so even the bounded input queue misbehaves under load.

## What Changes

- `CircularQueue` overflow becomes a true drop-oldest overwrite (advance `front` correctly) and reports whether an overwrite occurred, so callers can react.
- `VideoChunkDecoder` gains a decode-queue budget (`maxDecodeQueue` constructor option). When `decoder.decodeQueueSize` exceeds the budget, incoming delta chunks are dropped and the decoder enters **resync mode**: all deltas are dropped until the next keyframe arrives (VP8 delta frames cannot decode without their reference chain, so partial dropping is not meaningful).
- Input-queue overflow in `VideoChunkDecoder.enqueue` also triggers resync mode, since a dropped queued chunk breaks the same reference chain.
- Key chunks are always submitted to the decoder — a keyframe resynchronizes the stream by itself.
- A `droppedCount` counter tracks dropped chunks for observability.
- `AudioChunkDecoder` gains the same `decodeQueueSize` budget check. Opus frames are independently decodable, so audio drops without resync mode — the frame is simply skipped.
- No public API changes: `enqueue`, `configure`, `process`, `reset` signatures and the `{type, ts, body}` chunk shape stay as-is.

## Capabilities

### New Capabilities

- `media-decoding`: Bounded submission of encoded media chunks to WebCodecs decoders — input-queue overflow semantics, decode-queue budgets, drop policy under decode overload, and stream resynchronization rules for inter-predicted video.

### Modified Capabilities

<!-- None — no existing specs. -->

## Impact

- **Code**: `src/videoDecoder.js`, `src/audioDecoder.js`, `src/circularQueue.js`. Callers (`remoteUserPlayer.js`, `participant_player.js`) are unaffected.
- **Tests**: new colocated vitest files for `CircularQueue` and the decoder drop/resync behavior (`*.test.js`, per project convention).
- **Behavior**: under decode overload, video freezes on the last decoded frame until the next keyframe (worst case ~`keyInterval` = 60 encoded frames, ~2s at 30fps) instead of accumulating unbounded latency. Brief gaps replace runaway lag.
- **Out of scope** (separate follow-ups): decoder `error`-state recovery/reconfigure, unhandled `decoder.flush()` promise rejection, keyframe-request back-channel to the encoder.
