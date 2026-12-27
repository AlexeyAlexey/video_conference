# stream-transport Specification

## Purpose

Guarantees that media chunks handed to the WebTransport session either reach the stream server or trigger session recovery — a silently stalled or dead session is detected and reconnected instead of swallowing writes forever.

## Requirements

### Requirement: Outbound writes are serialized in enqueue order

The transport SHALL write queued chunks to the stream one at a time and in enqueue order, using a single active writer pump at any moment.

#### Scenario: Chunks sent in order

- **WHEN** chunks A, B, C are enqueued while connected
- **THEN** they are written to the stream in the order A, B, C and no write for B starts before A's write settles

#### Scenario: Concurrent enqueue does not fork the pump

- **WHEN** new chunks are enqueued while a write is in flight
- **THEN** exactly one pump continues draining the queue; no second pump is spawned

### Requirement: Send backpressure is observed before every write

Before writing each chunk the transport SHALL wait for the stream writer to report available capacity (writable signal / positive desired size) instead of queueing writes unconditionally.

#### Scenario: Write waits for capacity

- **WHEN** the stream writer reports no remaining send capacity
- **THEN** the next chunk is not handed to `write()` until the writer signals it is writable again

#### Scenario: In-flight writes stay bounded

- **WHEN** chunks are produced faster than the transport accepts them
- **THEN** the number of in-flight writes never exceeds one, and excess chunks remain in the pending queue subject to queue bounds

### Requirement: Stalled writes trigger session recovery

When a write or a wait-for-capacity does not settle within the configured stall timeout, the transport SHALL treat the session as failed and initiate reconnection.

#### Scenario: Write never settles

- **WHEN** `write()` neither resolves nor rejects within the stall timeout
- **THEN** the transport stops accepting chunks for that session and reconnects

#### Scenario: Capacity wait never settles

- **WHEN** waiting for writable capacity exceeds the stall timeout
- **THEN** the transport treats the session as failed and reconnects

### Requirement: Session closure triggers recovery

The transport SHALL monitor the session's closed signal; when the session closes or fails without an explicit local disconnect, writes SHALL stop and reconnection SHALL be initiated.

#### Scenario: Unexpected session close

- **WHEN** the session's closed signal settles while not explicitly disconnected
- **THEN** writes for that session stop being accepted and reconnection is initiated

#### Scenario: Close during explicit disconnect

- **WHEN** the session closes after the caller requested disconnect
- **THEN** no reconnection is initiated

### Requirement: Reconnection restores writability and drops stale chunks

On session replacement the transport SHALL clear the disconnected flag, discard chunks queued for the dead session, and retry connect using exponential backoff with jitter up to a maximum delay and a bounded number of attempts.

#### Scenario: Reconnect resets disconnected state

- **WHEN** a session that was marked disconnected successfully reconnects
- **THEN** subsequent chunks are accepted and written to the new stream

#### Scenario: Stale queue discarded

- **WHEN** the session is replaced after a failure
- **THEN** chunks enqueued for the failed session are dropped rather than written to the new stream

#### Scenario: Backoff bounds retries

- **WHEN** reconnect attempts keep failing
- **THEN** delays grow exponentially with jitter up to the configured maximum delay, and the transport gives up after the configured maximum attempts

### Requirement: Read-loop failure triggers recovery

When the inbound stream completes unexpectedly (`done`) or a read fails while not reconnecting or disconnected, the transport SHALL treat it as session failure and initiate reconnection; after reconnect the caller's read loop can consume the new session's stream.

#### Scenario: Half-close triggers reconnect

- **WHEN** the inbound stream returns `done` while the call is active
- **THEN** the transport initiates reconnection

#### Scenario: Read resumes after reconnect

- **WHEN** reconnection succeeds after a read failure
- **THEN** subsequent reads consume chunks from the new session's stream, not the failed one

### Requirement: Pending outbound queue is bounded with drop-oldest

The pending write queue SHALL have a bounded capacity; on overflow the oldest pending chunk SHALL be discarded.

#### Scenario: Overflow drops oldest

- **WHEN** the pending queue is full and a new chunk is enqueued
- **THEN** the oldest pending chunk is dropped and the new chunk is retained

### Requirement: Explicit disconnect is terminal

After `disconnect()` the transport SHALL accept no writes, SHALL initiate no reconnection, and SHALL close the underlying session.

#### Scenario: Writes rejected after disconnect

- **WHEN** a chunk is enqueued after `disconnect()`
- **THEN** it is not written to the stream

#### Scenario: No reconnect after disconnect

- **WHEN** the session closes following `disconnect()`
- **THEN** no reconnection is attempted
