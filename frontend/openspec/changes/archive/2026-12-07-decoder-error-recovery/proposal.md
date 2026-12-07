# Proposal

## Why

Per the WebCodecs spec, any decode error closes a decoder permanently (`state: 'closed'`). Once that happens, `process()` in both `VideoChunkDecoder` and `AudioChunkDecoder` silently drops every subsequent chunk — input keeps flowing and health checks keep ticking, but the stream is dead forever with no recovery path. A single lost keyframe (startup race while `isConfigSupported` is awaited, corrupt packet, or the `ConferenceParticipantManager` `.play()` TypeError that discards a participant's first chunk) is enough to brick the decoder for the rest of the call.

## What Changes

- `VideoChunkDecoder` and `AudioChunkDecoder` self-heal after decoder errors, fully encapsulated in each class:
  - Store the last successful decoder config for reuse during recovery.
  - Detect a dead decoder lazily on the next `process()` call (`state === 'closed'`), distinguishing it from "not yet configured" (`decoder === null` after construction or `reset()`), which must NOT be resurrected.
  - Reconfigure a fresh decoder with the stored config. Video additionally enters resync mode so the stream resynchronizes on the next keyframe; audio needs no resync because Opus frames decode independently.
  - The chunk that observed the dead decoder is re-evaluated after reconfiguration — a video keyframe is not wasted; an audio chunk submits normally.
  - A circuit breaker bounds recovery: after a configured number of consecutive failed recoveries the decoder stays dead and the failure is logged, preventing configure→error→configure hot loops on persistently broken streams.
- Chunks dropped because the decoder is not configured are counted and logged once per transition instead of silently dropped (or logged per-chunk).
- `decode()` synchronous failures are counted; if the decoder ended up `closed`, the same recovery path handles it.
- Fix `ConferenceParticipantManager.playVideo()` calling nonexistent `.play()` — it throws a TypeError that discards a new participant's first video chunk (usually the keyframe), a known trigger for the decode error this change recovers from.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `media-decoding`: adds requirements for detecting a closed/errored decoder in video and audio decoding stages, lazy self-healing reconfiguration (resync-on-keyframe for video, direct resubmission for audio), a bounded recovery budget, and observability of non-configured drops.

## Impact

- `src/videoDecoder.js` — recovery state, lazy reconfigure in `process()`, error logging, config retained.
- `src/audioDecoder.js` — same recovery skeleton; no resync (Opus frames independent); `AudioContext`/`AudioWorkletNode` survive reconfiguration.
- `src/conferenceCall/conferenceParticipantManager.js` — `.play(videoChunk)` → `.playVideo(videoChunk)`.
- `src/videoDecoder.test.js`, `src/audioDecoder.test.js` — tests for recovery on closed decoder, breaker exhaustion, no-resurrection-after-reset; video additionally covers resync-after-recovery.
- No API, protocol, or dependency changes. `RemoteUserPlayer` and callers need no modifications.
