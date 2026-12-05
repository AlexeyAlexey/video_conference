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
