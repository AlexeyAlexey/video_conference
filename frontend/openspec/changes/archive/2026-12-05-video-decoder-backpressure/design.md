# Design

## Context

Two queues sit between the network and the decoder (see proposal.md — Why):

```
reader -> enqueue -> circularQueue (cap 50) -> _pump -> decoder.decode()
                                                          |
                                              decodeQueueSize (unbounded)
                                                          |
                                              output(frame) -> writer -> <video>
```

Constraints that shape the approach:

- VP8 uses full inter-frame prediction: dropping any delta chunk makes every subsequent delta undecodable until the next keyframe, regardless of *where* the drop happens (input queue or decoder queue).
- The encoder emits a keyframe every `keyInterval = 60` frames (~2s at 30fps) and there is no keyframe-request back-channel.
- `AudioChunkDecoder` submits all Opus frames as independent `'key'` chunks; audio has no reference chain.
- `CircularQueue` is shared by both decoders; its overflow path (`front = 0`) corrupts ordering.
- `process()` is synchronous submit-time code inside the `_pump` drain loop — the natural place to check `decoder.decodeQueueSize`.

## Goals / Non-Goals

**Goals:**

- Bound `decodeQueueSize` for both video and audio decoders.
- Correct resync semantics for video: any delta loss triggers drop-until-keyframe.
- Fix `CircularQueue` drop-oldest so it preserves FIFO order and reports overwrites.
- Observable drops via a `droppedCount` counter.
- Zero API changes for callers (`remoteUserPlayer`, `participant_player`).

**Non-Goals:**

- Decoder `error`-state recovery / reconfigure (findings follow-up).
- Keyframe-request back-channel to the encoder (would cut resync gap from ~2s to ~RTT; separate change).
- Pump gating via the `dequeue` event (rejected alternative, below).
- Removing the dead `lossRate` option or commented code blocks.

## Decisions

### 1. Drop-to-resync over pump gating

Chosen: when `decodeQueueSize >= maxDecodeQueue`, drop the chunk; for video enter resync mode until a keyframe.

Alternative considered: gate `_pump` on a `dequeue` event (pause submitting until the decoder drains). Rejected because it relocates pressure into the input queue, which then overflows — and for live video, buffered-late frames are worse than dropped frames. The user chose drop explicitly: brief freeze-until-keyframe beats unbounded lag.

### 2. Resync flag lives in `VideoChunkDecoder`, not `CircularQueue`

Only the video stage knows chunk `type` and can distinguish key from delta. `CircularQueue` stays a dumb FIFO whose only new job is reporting *that* an overwrite happened (return value); `enqueue` maps that to `resync = true`. This keeps `CircularQueue` correct for `AudioChunkDecoder`, where drop-oldest is already the right policy (Opus frames are independent).

### 3. Check `decodeQueueSize` at submit time in `process()`

Synchronous, single-threaded, and placed at the exact submit site — no event subscription needed. Sketched logic:

```
process(chunk):
  if decoder not configured: return
  if resync and chunk.type !== 'key': drop; return
  if decodeQueueSize >= maxDecodeQueue:
      if chunk.type === 'key': decode; resync = false      // self-resyncing
      else: drop; resync = true                            // chain now broken
  else:
      decode; resync = false
```

`enqueue(chunk)`:

```
if resync and chunk.type !== 'key': droppedCount++; return
if circularQueue.enqueue(chunk) reported overwrite: resync = true
_pump()
```

Note: a keyframe dropped at input admission still costs up to ~2s — when `resync` is active and a key arrives, admit it immediately rather than queueing it behind stale deltas. Simpler alternative: always admit keys through the queue (they're decoded eventually). Decide during implementation; spec only requires the observable outcome (key exits resync and is submitted).

### 4. Budgets are constructor options

`maxDecodeQueue` on `VideoChunkDecoder` (default ~8–10; at 30fps that's already 300ms+ of decoder backlog) and on `AudioChunkDecoder` (default ~20; Opus frames ~20ms each ≈ 400ms). Exposed so multi-participant conferences can tune down per-decoder.

### 5. `await Promise.resolve()` in `_pump` stays

It no longer paces anything meaningful but remains a correct, cheap fairness yield; removing it is unrelated churn.

### 6. Audio gets the same budget check, no resync

One-line guard in `AudioChunkDecoder.process`: skip `decode()` when over budget. No flag needed since frames are independent.

## Risks / Trade-offs

- **Resync gap up to ~2s** → Mitigate later with a keyframe-request event over the conference event stream; for now `droppedCount` makes the behavior observable in logs.
- **Bursty loss cascades**: an input-queue overflow mid-GOP discards everything until the next key — same outcome as before, but now explicit and counted rather than silently corrupt.
- **`decodeQueueSize` is Chrome/Safari-supported**; if a browser lacks it, the guard must degrade to current behavior (treat missing value as 0/always-submit) rather than throwing.
- **`droppedCount` unbounded growth** → reset it in `reset()` alongside the queue.
- **CircularQueue return-value change** → additive only; existing callers that ignore it behave as today (now with correct ordering).

## Migration Plan

Client-side behavior only; no migration. Roll back by reverting the three file edits.

## Open Questions

- Exact default budgets (8 vs 10 video, 20 audio) — tune against real decode rates; safe to adjust post-merge since they're options.
- Whether `lossRate` should be repurposed as a drop simulator for manual testing — currently dead code; left for a cleanup pass.
