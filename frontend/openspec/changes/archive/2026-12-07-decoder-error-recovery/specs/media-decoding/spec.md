# Spec Delta

## ADDED Requirements

### Requirement: Decoder error marks the stage for recovery

When a media decoder reports an error or ends up closed after a submission failure, the affected decoding stage SHALL record that recovery is needed.

#### Scenario: Error callback flags recovery

- **WHEN** a media decoder reports a decode error
- **THEN** the decoding stage records that recovery is needed

#### Scenario: Submission failure with closed decoder flags recovery

- **WHEN** submitting a chunk fails and the decoder is left in the closed state
- **THEN** the decoding stage records that recovery is needed

### Requirement: Dead video decoder recovers lazily with resync

When a video chunk is processed while the video decoder needs recovery, the video decoding stage SHALL rebuild the decoder using the last applied configuration, enter resync mode, and re-evaluate the current chunk under the rebuilt decoder.

#### Scenario: Recovery on next chunk after error

- **WHEN** the video decoder is marked for recovery and the next chunk is processed
- **THEN** a fresh decoder is configured with the last applied configuration and resync mode becomes active

#### Scenario: Keyframe is not wasted during recovery

- **WHEN** the video chunk that triggers recovery is a keyframe
- **THEN** after reconfiguration the keyframe is submitted and resync mode clears

#### Scenario: Delta is dropped during recovery

- **WHEN** the video chunk that triggers recovery is a delta chunk
- **THEN** after reconfiguration the delta is dropped under resync mode

### Requirement: Dead audio decoder recovers lazily without resync

When an audio chunk is processed while the audio decoder needs recovery, the audio decoding stage SHALL rebuild the decoder using the last applied configuration and re-evaluate the current chunk. Audio frames decode independently, so no resync applies.

#### Scenario: Recovery on next chunk after error

- **WHEN** the audio decoder is marked for recovery and the next chunk is processed
- **THEN** a fresh decoder is configured with the last applied configuration

#### Scenario: Chunk submitted after recovery

- **WHEN** the audio chunk that triggers recovery is re-evaluated
- **THEN** after reconfiguration the chunk is submitted to the decoder without waiting for a keyframe

### Requirement: Recovery attempts are bounded

Consecutive recovery attempts of a decoding stage SHALL be bounded by a configured budget. Once the budget is exhausted the stage SHALL stop recovering, keep dropping chunks, and report the failure. A successfully decoded output SHALL reset the consecutive-failure count.

#### Scenario: Breaker trips after repeated failures

- **WHEN** a decoder fails again after each of the configured number of consecutive recoveries
- **THEN** no further recovery is attempted, chunks continue to be dropped, and the failure is reported

#### Scenario: Decoded output resets the budget

- **WHEN** a decoder emits decoded output after a recovery
- **THEN** the consecutive-failure count is reset

### Requirement: Absent decoder is never resurrected

A decoding stage whose decoder was never configured or was explicitly reset SHALL NOT self-reconfigure; arriving chunks SHALL be dropped and counted without logging per chunk.

#### Scenario: Chunks dropped before configuration

- **WHEN** chunks arrive before the decoder is configured
- **THEN** each chunk is dropped without submission and counted

#### Scenario: No resurrection after reset

- **WHEN** the stage is reset while recovery is pending and a chunk arrives
- **THEN** no decoder is created and the chunk is dropped

## MODIFIED Requirements

### Requirement: Dropped chunks are counted

Each media decoding stage SHALL maintain a count of chunks dropped since its last reset, covering budget drops, resync-mode drops, and drops while no configured decoder is available.

#### Scenario: Counter reflects drops

- **WHEN** three chunks have been dropped since the last reset
- **THEN** the dropped-chunk count equals three

#### Scenario: Unavailable-decoder drops counted

- **WHEN** the decoder has not been configured yet and a chunk is processed
- **THEN** the chunk is dropped without submission and the dropped-chunk count increases
