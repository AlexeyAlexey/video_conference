import { describe, it, expect, vi, beforeEach, afterEach } from 'vitest';
import { VideoChunkDecoder } from './videoDecoder.js';

// Silence HealthCheck speed logs
vi.spyOn(console, 'log').mockImplementation(() => {});

class FakeEncodedVideoChunk {
  constructor(init) { Object.assign(this, init); }
}

function fakeDecoder(queueSize = 0) {
  return {
    state: 'configured',
    decodeQueueSize: queueSize,
    decode: vi.fn(),
    flush: vi.fn(),
    close: vi.fn(),
  };
}

const delta = (ts) => ({ type: 'delta', ts, body: new Uint8Array([ts]) });
const key = (ts) => ({ type: 'key', ts, body: new Uint8Array([ts]) });

// let the async _pump drain
const flush = () => new Promise((r) => setTimeout(r, 0));

describe('VideoChunkDecoder backpressure', () => {
  beforeEach(() => {
    vi.stubGlobal('EncodedVideoChunk', FakeEncodedVideoChunk);
  });

  afterEach(() => {
    vi.unstubAllGlobals();
  });

  it('exposes maxDecodeQueue, resync and droppedCount', () => {
    const d = new VideoChunkDecoder({ writable: {} });
    expect(d.maxDecodeQueue).toBe(8);
    expect(d.resync).toBe(false);
    expect(d.droppedCount).toBe(0);
  });

  it('decodes chunks normally while under budget', async () => {
    const d = new VideoChunkDecoder({ writable: {} });
    d.decoder = fakeDecoder(0);

    d.enqueue(delta(1));
    d.enqueue(delta(2));
    await flush();

    expect(d.decoder.decode).toHaveBeenCalledTimes(2);
    expect(d.droppedCount).toBe(0);
  });

  it('drops a delta over the decode budget and enters resync', async () => {
    const d = new VideoChunkDecoder({ writable: {}, maxDecodeQueue: 4 });
    d.decoder = fakeDecoder(10);

    d.enqueue(delta(1));
    await flush();

    expect(d.decoder.decode).not.toHaveBeenCalled();
    expect(d.resync).toBe(true);
    expect(d.droppedCount).toBe(1);
  });

  it('keeps dropping deltas until a keyframe resyncs the stream', async () => {
    const d = new VideoChunkDecoder({ writable: {}, maxDecodeQueue: 4 });
    d.decoder = fakeDecoder(10);

    d.enqueue(delta(1)); // dropped over budget -> resync
    await flush();

    d.decoder.decodeQueueSize = 0; // decoder drains while we resync
    d.enqueue(delta(2)); // dropped at admission: resync active
    d.enqueue(delta(3)); // dropped at admission
    await flush();
    expect(d.decoder.decode).not.toHaveBeenCalled();
    expect(d.droppedCount).toBe(3);

    d.enqueue(key(4)); // admitted, resyncs
    await flush();
    expect(d.decoder.decode).toHaveBeenCalledTimes(1);
    expect(d.decoder.decode.mock.calls[0][0].type).toBe('key');
    expect(d.resync).toBe(false);

    d.enqueue(delta(5)); // normal again
    await flush();
    expect(d.decoder.decode).toHaveBeenCalledTimes(2);
  });

  it('always submits keyframes even over budget', async () => {
    const d = new VideoChunkDecoder({ writable: {}, maxDecodeQueue: 4 });
    d.decoder = fakeDecoder(50);

    d.enqueue(key(1));
    await flush();

    expect(d.decoder.decode).toHaveBeenCalledTimes(1);
    expect(d.resync).toBe(false);
  });

  it('enters resync when the input queue overflows', async () => {
    const d = new VideoChunkDecoder({ writable: {}, maxQueue: 2, maxDecodeQueue: 100 });
    d.decoder = fakeDecoder(0);
    d.processing = true; // hold the pump so the queue can fill

    d.enqueue(key(1));
    d.enqueue(delta(2));
    d.enqueue(delta(3)); // overflows cap-2 queue -> drops key(1) -> resync

    expect(d.resync).toBe(true);
  });

  it('clears resync and droppedCount on reset', () => {
    const d = new VideoChunkDecoder({ writable: {} });
    d.resync = true;
    d.droppedCount = 7;

    d.reset();

    expect(d.resync).toBe(false);
    expect(d.droppedCount).toBe(0);
  });

  it('submits normally when decodeQueueSize is unsupported', async () => {
    const d = new VideoChunkDecoder({ writable: {} });
    d.decoder = {
      state: 'configured',
      decode: vi.fn(),
      flush: vi.fn(),
      close: vi.fn(),
    }; // no decodeQueueSize property

    d.enqueue(delta(1));
    await flush();

    expect(d.decoder.decode).toHaveBeenCalledTimes(1);
    expect(d.droppedCount).toBe(0);
  });
});
