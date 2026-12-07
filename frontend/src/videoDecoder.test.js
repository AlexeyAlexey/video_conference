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

class FakeVideoDecoder {
  static instances = [];
  constructor(callbacks) {
    this.callbacks = callbacks;
    this.state = 'unconfigured';
    this.decodeQueueSize = 0;
    this.decode = vi.fn();
    this.flush = vi.fn();
    this.close = vi.fn(() => { this.state = 'closed'; });
    FakeVideoDecoder.instances.push(this);
  }
  configure(config) {
    this.config = config;
    this.state = 'configured';
  }
}

describe('VideoChunkDecoder recovery', () => {
  let warnSpy;
  let errorSpy;

  beforeEach(() => {
    vi.stubGlobal('EncodedVideoChunk', FakeEncodedVideoChunk);
    vi.stubGlobal('VideoDecoder', FakeVideoDecoder);
    FakeVideoDecoder.instances = [];
    warnSpy = vi.spyOn(console, 'warn').mockImplementation(() => {});
    errorSpy = vi.spyOn(console, 'error').mockImplementation(() => {});
  });

  afterEach(() => {
    warnSpy.mockRestore();
    errorSpy.mockRestore();
    vi.unstubAllGlobals();
  });

  it('exposes recovery defaults', () => {
    const d = new VideoChunkDecoder({ writable: {} });
    expect(d.maxRecoveries).toBe(5);
    expect(d.consecutiveRecoveries).toBe(0);
    expect(d.lastConfig).toBeNull();
  });

  it('recovers a closed decoder on the next keyframe and clears resync', async () => {
    const d = new VideoChunkDecoder({ writable: {} });
    d.configure({ codec: 'vp8' });
    const dead = d.decoder;
    dead.state = 'closed'; // a decode error closed it permanently

    d.enqueue(key(1));
    await flush();

    expect(d.decoder).not.toBe(dead);
    expect(dead.close).toHaveBeenCalled();
    expect(d.decoder.state).toBe('configured');
    expect(d.decoder.config).toEqual({ codec: 'vp8' });
    expect(d.decoder.decode).toHaveBeenCalledTimes(1);
    expect(d.decoder.decode.mock.calls[0][0].type).toBe('key');
    expect(d.resync).toBe(false);
    expect(d.consecutiveRecoveries).toBe(1);
  });

  it('waits for a keyframe after configure before submitting deltas', async () => {
    const d = new VideoChunkDecoder({ writable: {} });
    d.configure({ codec: 'vp8' });

    d.enqueue(delta(1));
    d.enqueue(delta(2));
    await flush();

    expect(d.decoder.decode).not.toHaveBeenCalled();
    expect(d.resync).toBe(true);
    expect(d.droppedCount).toBe(2);

    d.enqueue(key(3));
    await flush();
    expect(d.decoder.decode).toHaveBeenCalledTimes(1);
    expect(d.resync).toBe(false);
  });

  it('drops deltas at admission while resyncing and recovers on the next keyframe', async () => {
    const d = new VideoChunkDecoder({ writable: {} });
    d.configure({ codec: 'vp8' });
    d.decoder.state = 'closed';

    // configure() entered resync: the delta is dropped at admission and never
    // reaches the closed decoder
    d.enqueue(delta(1));
    await flush();

    expect(FakeVideoDecoder.instances).toHaveLength(1);
    expect(d.consecutiveRecoveries).toBe(0);
    expect(d.decoder.decode).not.toHaveBeenCalled();
    expect(d.resync).toBe(true);
    expect(d.droppedCount).toBe(1);

    d.enqueue(key(2));
    await flush();
    expect(FakeVideoDecoder.instances).toHaveLength(2);
    expect(d.consecutiveRecoveries).toBe(1);
    expect(d.decoder.decode).toHaveBeenCalledTimes(1);
    expect(d.resync).toBe(false);
  });

  it('drops and counts chunks while decoder is null without creating one', async () => {
    const d = new VideoChunkDecoder({ writable: {} });
    console.log.mockClear();

    d.enqueue(delta(1));
    d.enqueue(key(2));
    d.enqueue(delta(3));
    await flush();

    expect(d.decoder).toBeNull();
    expect(d.droppedCount).toBe(3);
    expect(FakeVideoDecoder.instances).toHaveLength(0);
    // logged once on transition into the dead state, not per chunk
    const deadLogs = console.log.mock.calls.filter(
      (args) => String(args[0]).includes('decoder is not configured'));
    expect(deadLogs).toHaveLength(1);
  });

  it('does not resurrect after reset during pending recovery', async () => {
    const d = new VideoChunkDecoder({ writable: {} });
    d.configure({ codec: 'vp8' });
    d.decoder.state = 'closed';
    d.enqueue(key(1)); // passes the resync gate, witnesses the dead decoder -> recovery #1
    await flush();
    expect(d.consecutiveRecoveries).toBe(1);
    d.decoder.state = 'closed'; // dies again, recovery pending on next chunk

    d.reset();
    expect(d.lastConfig).toBeNull();
    expect(d.consecutiveRecoveries).toBe(0);
    expect(d.resync).toBe(false);
    expect(d.droppedCount).toBe(0);

    const built = FakeVideoDecoder.instances.length;
    d.enqueue(key(9));
    await flush();
    expect(d.decoder).toBeNull();
    expect(FakeVideoDecoder.instances).toHaveLength(built);
    expect(d.droppedCount).toBe(1);
  });

  it('stops recovering after maxRecoveries and keeps dropping chunks', async () => {
    const d = new VideoChunkDecoder({ writable: {}, maxRecoveries: 3 });
    d.configure({ codec: 'vp8' });

    for (let i = 0; i < 3; i++) {
      d.decoder.state = 'closed';    // decoder died again
      d.enqueue(key(i + 1));         // witnesses it -> recovery
      await flush();
      expect(d.consecutiveRecoveries).toBe(i + 1);
      expect(d.decoder.decode).toHaveBeenCalledTimes(1); // keyframe submitted
    }
    expect(FakeVideoDecoder.instances).toHaveLength(1 + 3);

    d.decoder.state = 'closed';
    d.enqueue(key(99));
    d.enqueue(key(100));
    await flush();

    expect(FakeVideoDecoder.instances).toHaveLength(4); // no further reconfigures
    expect(d.consecutiveRecoveries).toBe(3);
    expect(d.droppedCount).toBe(2);
    expect(errorSpy).toHaveBeenCalledTimes(1); // breaker trip logged once at error level
  });

  it('resets consecutiveRecoveries when the decoder emits a frame', async () => {
    const d = new VideoChunkDecoder({ writable: { write: vi.fn().mockResolvedValue() } });
    d.configure({ codec: 'vp8' });
    d.decoder.state = 'closed';
    d.enqueue(key(1));
    await flush();
    expect(d.consecutiveRecoveries).toBe(1);

    const frame = { close: vi.fn() };
    d.decoder.callbacks.output(frame);
    await flush();

    expect(d.consecutiveRecoveries).toBe(0);
    expect(frame.close).toHaveBeenCalled();
  });

  it('recovers on the next chunk after a failed decode submission', async () => {
    const d = new VideoChunkDecoder({ writable: {} });
    d.configure({ codec: 'vp8' });
    const dead = d.decoder;
    dead.decode = vi.fn(() => { dead.state = 'closed'; throw new Error('boom'); });

    d.enqueue(key(1)); // submission throws, decoder left closed, drop counted
    await flush();
    expect(d.droppedCount).toBe(1);
    expect(d.consecutiveRecoveries).toBe(0);

    d.enqueue(key(2)); // observes the closed decoder -> recovery
    await flush();
    expect(d.decoder).not.toBe(dead);
    expect(d.consecutiveRecoveries).toBe(1);
    expect(d.decoder.decode).toHaveBeenCalledTimes(1);
    expect(d.resync).toBe(false);
  });
});
