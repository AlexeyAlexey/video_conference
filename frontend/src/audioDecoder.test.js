import { describe, it, expect, vi, beforeEach, afterEach } from 'vitest';
import { AudioChunkDecoder } from './audioDecoder.js';

class FakeEncodedAudioChunk {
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

const chunk = (ts) => ({ type: 'key', ts, body: new Uint8Array([ts]) });

// let the async _pump drain
const flush = () => new Promise((r) => setTimeout(r, 0));

describe('AudioChunkDecoder backpressure', () => {
  beforeEach(() => {
    vi.stubGlobal('EncodedAudioChunk', FakeEncodedAudioChunk);
  });

  afterEach(() => {
    vi.unstubAllGlobals();
  });

  it('exposes maxDecodeQueue and droppedCount', () => {
    const d = new AudioChunkDecoder();
    expect(d.maxDecodeQueue).toBe(20);
    expect(d.droppedCount).toBe(0);
  });

  it('decodes chunks normally while under budget', async () => {
    const d = new AudioChunkDecoder();
    d.decoder = fakeDecoder(0);

    d.enqueue(chunk(1));
    await flush();

    expect(d.decoder.decode).toHaveBeenCalledTimes(1);
    expect(d.droppedCount).toBe(0);
  });

  it('skips submission over the decode budget without resync', async () => {
    const d = new AudioChunkDecoder({ maxDecodeQueue: 4 });
    d.decoder = fakeDecoder(10);

    d.enqueue(chunk(1));
    await flush();

    expect(d.decoder.decode).not.toHaveBeenCalled();
    expect(d.droppedCount).toBe(1);

    d.decoder.decodeQueueSize = 0; // decoder drains
    d.enqueue(chunk(2)); // submits normally - audio frames are independent
    await flush();

    expect(d.decoder.decode).toHaveBeenCalledTimes(1);
    expect(d.decoder.decode.mock.calls[0][0].data).toEqual(new Uint8Array([2]));
  });
});

class FakeAudioDecoder {
  static instances = [];
  constructor(callbacks) {
    this.callbacks = callbacks;
    this.state = 'unconfigured';
    this.decodeQueueSize = 0;
    this.decode = vi.fn();
    this.flush = vi.fn();
    this.close = vi.fn(() => { this.state = 'closed'; });
    FakeAudioDecoder.instances.push(this);
  }
  configure(config) {
    this.config = config;
    this.state = 'configured';
  }
}

describe('AudioChunkDecoder recovery', () => {
  let warnSpy;
  let errorSpy;

  beforeEach(() => {
    vi.stubGlobal('EncodedAudioChunk', FakeEncodedAudioChunk);
    vi.stubGlobal('AudioDecoder', FakeAudioDecoder);
    FakeAudioDecoder.instances = [];
    warnSpy = vi.spyOn(console, 'warn').mockImplementation(() => {});
    errorSpy = vi.spyOn(console, 'error').mockImplementation(() => {});
  });

  afterEach(() => {
    warnSpy.mockRestore();
    errorSpy.mockRestore();
    vi.unstubAllGlobals();
  });

  it('exposes recovery defaults', () => {
    const d = new AudioChunkDecoder();
    expect(d.maxRecoveries).toBe(5);
    expect(d.consecutiveRecoveries).toBe(0);
    expect(d.lastConfig).toBeNull();
  });

  it('recovers a closed decoder and submits the witnessing chunk', async () => {
    const d = new AudioChunkDecoder();
    d.configure({ codec: 'opus', sampleRate: 48000, numberOfChannels: 2 });
    const dead = d.decoder;
    dead.state = 'closed'; // a decode error closed it permanently

    d.enqueue(chunk(1));
    await flush();

    expect(d.decoder).not.toBe(dead);
    expect(dead.close).toHaveBeenCalled();
    expect(d.decoder.state).toBe('configured');
    expect(d.decoder.decode).toHaveBeenCalledTimes(1); // no keyframe wait
    expect(d.consecutiveRecoveries).toBe(1);
    expect(d.configured).toBe(true);
  });

  it('drops and counts chunks while decoder is null without creating one', async () => {
    const d = new AudioChunkDecoder();
    const logSpy = vi.spyOn(console, 'log').mockImplementation(() => {});

    d.enqueue(chunk(1));
    d.enqueue(chunk(2));
    await flush();

    expect(d.decoder).toBeNull();
    expect(d.droppedCount).toBe(2);
    expect(FakeAudioDecoder.instances).toHaveLength(0);
    expect(logSpy).toHaveBeenCalledTimes(1); // logged once, not per chunk
    logSpy.mockRestore();
  });

  it('does not resurrect after reset during pending recovery', async () => {
    const d = new AudioChunkDecoder();
    d.configure({ codec: 'opus' });
    d.decoder.state = 'closed';
    d.enqueue(chunk(1)); // witnesses the dead decoder -> recovery #1
    await flush();
    expect(d.consecutiveRecoveries).toBe(1);
    d.decoder.state = 'closed'; // dies again, recovery pending on next chunk

    await d.reset();
    expect(d.lastConfig).toBeNull();
    expect(d.consecutiveRecoveries).toBe(0);
    expect(d.configured).toBe(false);
    expect(d.droppedCount).toBe(0);

    const built = FakeAudioDecoder.instances.length;
    d.enqueue(chunk(9));
    await flush();
    expect(d.decoder).toBeNull();
    expect(FakeAudioDecoder.instances).toHaveLength(built);
    expect(d.droppedCount).toBe(1);
  });

  it('stops recovering after maxRecoveries and keeps dropping chunks', async () => {
    const d = new AudioChunkDecoder({ maxRecoveries: 2 });
    d.configure({ codec: 'opus' });

    for (let i = 0; i < 2; i++) {
      d.decoder.state = 'closed';    // decoder died again
      d.enqueue(chunk(i + 1));       // witnesses it -> recovery
      await flush();
      expect(d.consecutiveRecoveries).toBe(i + 1);
      expect(d.decoder.decode).toHaveBeenCalledTimes(1); // chunk submitted
    }
    expect(FakeAudioDecoder.instances).toHaveLength(1 + 2);

    d.decoder.state = 'closed';
    d.enqueue(chunk(9));
    d.enqueue(chunk(10));
    await flush();

    expect(FakeAudioDecoder.instances).toHaveLength(3); // no further reconfigures
    expect(d.droppedCount).toBe(2);
    expect(errorSpy).toHaveBeenCalledTimes(1); // breaker trip logged once at error level
  });

  it('resets consecutiveRecoveries when the decoder emits AudioData', async () => {
    const d = new AudioChunkDecoder();
    d.configure({ codec: 'opus' });
    d.decoder.state = 'closed';
    d.enqueue(chunk(1));
    await flush();
    expect(d.consecutiveRecoveries).toBe(1);

    const audioData = {
      numberOfChannels: 1,
      numberOfFrames: 2,
      copyTo: vi.fn(),
      close: vi.fn(),
    };
    d.decoder.callbacks.output(audioData);

    expect(d.consecutiveRecoveries).toBe(0);
    expect(audioData.close).toHaveBeenCalled();
  });
});
