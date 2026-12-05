# media-decoding Specification

## Purpose

Bounds how encoded media chunks are buffered and submitted to WebCodecs decoders so live playback latency stays bounded, and defines how the video stream resynchronizes after any chunk loss.

## Requirements

### Requirement: Input queue preserves FIFO order under overflow

The input queue for pending media chunks SHALL be a bounded FIFO. When the queue is full and a new chunk arrives, the queue SHALL discard the oldest pending chunk (drop-oldest), never reorder retained chunks, and never yield empty slots on dequeue. Enqueue SHALL report whether an overwrite occurred.

#### Scenario: FIFO order maintained

- **WHEN** chunks A, B, C are enqueued into a non-full queue
- **THEN** dequeue returns A, then B, then C, in arrival order

#### Scenario: Overflow drops the oldest chunk

- **WHEN** a full queue of capacity N receives a new chunk
- **THEN** the oldest pending chunk is discarded, the new chunk is retained, and enqueuing reports that an overwrite occurred

#### Scenario: No empty slots after overflow

- **WHEN** a queue overflows one or more times and is then drained
- **THEN** every dequeued item is a previously enqueued chunk and the queue reports empty only after all retained chunks are returned

### Requirement: Video decode submission is budget-bounded

Before submitting an encoded video chunk to the decoder, the video decoding stage SHALL check the decoder's pending-decode count and drop the chunk without submitting it when that count is at or above the configured budget.

#### Scenario: Delta dropped over budget

- **WHEN** the decoder's pending-decode count is at or above the budget and a delta chunk is dequeued
- **THEN** the chunk is not submitted to the decoder and the dropped-chunk counter increases

#### Scenario: Normal submission under budget

- **WHEN** the decoder's pending-decode count is below the budget and a chunk is dequeued
- **THEN** the chunk is submitted to the decoder

### Requirement: Video stream resynchronizes on keyframe after loss

Once any delta video chunk is dropped — whether by decode-budget overflow or input-queue overflow — the video decoding stage SHALL enter resync mode and drop every subsequent delta chunk until a keyframe chunk arrives, which exits resync mode.

#### Scenario: Deltas dropped until keyframe

- **WHEN** resync mode is active and delta chunks arrive
- **THEN** each delta chunk is dropped without submission

#### Scenario: Keyframe exits resync

- **WHEN** resync mode is active and a keyframe chunk arrives
- **THEN** resync mode is cleared and the keyframe is submitted to the decoder

#### Scenario: Input overflow triggers resync

- **WHEN** the video input queue reports an overwrite during enqueue
- **THEN** resync mode becomes active

### Requirement: Keyframes are always submitted

A keyframe video chunk SHALL be submitted to the decoder even when the pending-decode count is at or above the budget, because a keyframe resynchronizes the stream independently of prior frames.

#### Scenario: Key submitted over budget

- **WHEN** the decoder's pending-decode count is at or above the budget and a keyframe chunk is dequeued
- **THEN** the keyframe is submitted to the decoder and resync mode is cleared

### Requirement: Audio decode submission is budget-bounded

Before submitting an encoded audio chunk to the decoder, the audio decoding stage SHALL drop the chunk without submitting it when the decoder's pending-decode count is at or above the configured budget. Audio chunks are independently decodable, so no resync mode applies.

#### Scenario: Audio chunk skipped over budget

- **WHEN** the audio decoder's pending-decode count is at or above the budget and an audio chunk is dequeued
- **THEN** the chunk is not submitted and the dropped-chunk counter increases

#### Scenario: Next audio chunk decodes normally

- **WHEN** a dropped audio chunk was skipped and the pending-decode count later falls below the budget
- **THEN** the next audio chunk is submitted and decodes normally

### Requirement: Dropped chunks are counted

Each media decoding stage SHALL maintain a count of chunks dropped since its last reset, covering both budget drops and resync-mode drops.

#### Scenario: Counter reflects drops

- **WHEN** three chunks have been dropped since the last reset
- **THEN** the dropped-chunk count equals three
