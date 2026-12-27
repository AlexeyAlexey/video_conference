import { describe, it, expect, vi, beforeEach, afterEach } from 'vitest';
import { StreamServer } from './streamServer.js';

class FakeWebTransport {
  static instances = [];
  static readyMode = 'resolve'; // 'resolve' | 'reject' | 'hang'

  constructor(uri) {
    this.uri = uri;
    this.readyCtl = Promise.withResolvers();
    this.closedCtl = Promise.withResolvers();
    this.ready = this.readyCtl.promise;
    this.closed = this.closedCtl.promise;
    this.writer = null;
    this.readController = null;

    FakeWebTransport.instances.push(this);

    queueMicrotask(() => {
      if (FakeWebTransport.readyMode === 'resolve') {
        this.readyCtl.resolve();
      } else if (FakeWebTransport.readyMode === 'reject') {
        this.readyCtl.reject(new Error('connect failed'));
      }
      // 'hang': ready never settles
    });
  }

  createBidirectionalStream() {
    this.writer = {
      desiredSize: 1,
      ready: Promise.resolve(),
      write: vi.fn(() => Promise.resolve()),
    };
    const readable = new ReadableStream({
      start: (controller) => {
        this.readController = controller;
      },
    });
    return Promise.resolve({
      writable: { getWriter: () => this.writer },
      readable,
    });
  }

  createUnidirectionalStream() {
    return Promise.resolve({
      getWriter: () => ({ ready: Promise.resolve(), write: vi.fn(() => Promise.resolve()) }),
    });
  }

  get incomingUnidirectionalStreams() {
    return new ReadableStream({ start() {} });
  }

  close() {
    try {
      this.readController?.error(new Error('session closed'));
    } catch {
      // stream already closed or errored
    }
    this.closedCtl.resolve();
  }
}

const passthroughParser = () => ({
  transform: (chunk, controller) => controller.enqueue(chunk),
  reset: vi.fn(),
});

const flush = async () => {
  for (let i = 0; i < 10; i++) {
    await vi.advanceTimersByTimeAsync(0);
  }
};

async function createConnectedServer(opts = {}) {
  const server = new StreamServer('https://stream.example.com', null, passthroughParser(), opts);
  const connectPromise = server.connect();
  await flush();
  await connectPromise;
  return server;
}

describe('StreamServer', () => {
  beforeEach(() => {
    vi.useFakeTimers();
    FakeWebTransport.instances = [];
    FakeWebTransport.readyMode = 'resolve';
    vi.stubGlobal('WebTransport', FakeWebTransport);
    vi.spyOn(console, 'error').mockImplementation(() => {});
    vi.spyOn(console, 'info').mockImplementation(() => {});
    vi.spyOn(console, 'log').mockImplementation(() => {});
  });

  afterEach(() => {
    vi.useRealTimers();
    vi.unstubAllGlobals();
    vi.restoreAllMocks();
  });

  it('writes queued chunks in order with a single in-flight write', async () => {
    const server = await createConnectedServer({ reconnectBaseDelayMs: 10 });
    const session = FakeWebTransport.instances[0];

    const gates = [];
    let inFlight = 0;
    let maxInFlight = 0;
    session.writer.write = vi.fn(() => {
      inFlight += 1;
      maxInFlight = Math.max(maxInFlight, inFlight);
      const gate = Promise.withResolvers();
      gates.push(gate);
      return gate.promise.finally(() => { inFlight -= 1; });
    });

    server.write('A');
    server.write('B');
    server.write('C');
    await flush();

    expect(session.writer.write.mock.calls.map((call) => call[0])).toEqual(['A']);

    gates[0].resolve();
    await flush();
    expect(session.writer.write.mock.calls.map((call) => call[0])).toEqual(['A', 'B']);

    gates[1].resolve();
    await flush();
    gates[2].resolve();
    await flush();

    expect(session.writer.write.mock.calls.map((call) => call[0])).toEqual(['A', 'B', 'C']);
    expect(maxInFlight).toBe(1);
  });

  it('waits for writer.ready before handing a chunk to write()', async () => {
    const server = await createConnectedServer({ writeStallTimeoutMs: 60000 });
    const session = FakeWebTransport.instances[0];

    const readyGate = Promise.withResolvers();
    session.writer.desiredSize = 0;
    session.writer.ready = readyGate.promise;

    server.write('A');
    await flush();
    expect(session.writer.write).not.toHaveBeenCalled();

    session.writer.desiredSize = 1;
    readyGate.resolve();
    await flush();
    expect(session.writer.write).toHaveBeenCalledWith('A');
  });

  it('drops the oldest queued chunk on overflow and preserves enqueue order', async () => {
    const server = await createConnectedServer({ writeStallTimeoutMs: 60000 });
    const session = FakeWebTransport.instances[0];

    const readyGate = Promise.withResolvers();
    session.writer.ready = readyGate.promise;

    server.write('c1'); // dequeued, pump parked on writer.ready
    await flush();
    for (let i = 2; i <= 17; i++) { // 15-slot queue: c2..c17 -> c2 dropped
      server.write(`c${i}`);
    }

    readyGate.resolve();
    await flush();

    const written = session.writer.write.mock.calls.map((call) => call[0]);
    expect(written).toHaveLength(16);
    expect(written).not.toContain('c2');
    expect(written).toEqual([
      'c1',
      'c3', 'c4', 'c5', 'c6', 'c7', 'c8', 'c9', 'c10',
      'c11', 'c12', 'c13', 'c14', 'c15', 'c16', 'c17',
    ]);
  });

  it('reconnects when a write never settles', async () => {
    const server = await createConnectedServer({ writeStallTimeoutMs: 100, reconnectBaseDelayMs: 10 });
    const session = FakeWebTransport.instances[0];
    session.writer.write = vi.fn(() => new Promise(() => {})); // never settles

    server.write('A');
    await flush();
    expect(FakeWebTransport.instances).toHaveLength(1);

    await vi.advanceTimersByTimeAsync(150); // stall timeout fires
    await vi.advanceTimersByTimeAsync(50);  // backoff (10ms + jitter) + reconnect
    await flush();

    expect(FakeWebTransport.instances).toHaveLength(2);
    expect(server.isConnected()).toBe(true);
  });

  it('reconnects when writer.ready never settles', async () => {
    const server = await createConnectedServer({ writeStallTimeoutMs: 100, reconnectBaseDelayMs: 10 });
    const session = FakeWebTransport.instances[0];
    session.writer.ready = new Promise(() => {}); // never writable

    server.write('A');
    await vi.advanceTimersByTimeAsync(200);
    await flush();

    expect(FakeWebTransport.instances).toHaveLength(2);
  });

  it('reconnects when the session closed signal rejects', async () => {
    const server = await createConnectedServer({ reconnectBaseDelayMs: 10 });
    const session = FakeWebTransport.instances[0];

    session.closedCtl.reject(new Error('session failed'));
    await flush();
    expect(FakeWebTransport.instances).toHaveLength(1); // still backing off

    await vi.advanceTimersByTimeAsync(50);
    await flush();
    expect(FakeWebTransport.instances).toHaveLength(2);
  });

  it('does not reconnect when the session closes after disconnect(), and drops writes', async () => {
    const server = await createConnectedServer({ reconnectBaseDelayMs: 10 });
    const session = FakeWebTransport.instances[0];

    await server.disconnect();
    await flush();
    await vi.advanceTimersByTimeAsync(1000);

    expect(FakeWebTransport.instances).toHaveLength(1);

    server.write('A');
    await flush();
    expect(session.writer.write).not.toHaveBeenCalled();
  });

  it('reconnects instead of disabling writes on a STOP_SENDING write error', async () => {
    const server = await createConnectedServer({ reconnectBaseDelayMs: 10 });
    const session = FakeWebTransport.instances[0];
    session.writer.write = vi.fn(() => Promise.reject(new Error('Received STOP_SENDING.')));

    server.write('A');
    await flush();
    expect(server.disconnected).toBe(false);

    await vi.advanceTimersByTimeAsync(50);
    await flush();

    expect(FakeWebTransport.instances).toHaveLength(2);
    expect(server.isConnected()).toBe(true);
  });

  it('backs off exponentially with jitter and marks disconnected after max attempts', async () => {
    FakeWebTransport.readyMode = 'reject';
    const server = new StreamServer('https://stream.example.com', null, passthroughParser(), {});
    await server.connect();
    await flush();
    expect(server.connected).toBe(false);

    server.write('A'); // pump hits the rejected writer promise -> triggers reconnect
    await vi.advanceTimersByTimeAsync(400000);
    await flush();

    expect(server.reconnectAttempts).toBe(10);
    expect(server.disconnected).toBe(true);
    expect(server.connected).toBe(false);
    expect(server.isConnected()).toBe(false);

    const delays = console.error.mock.calls
      .map((call) => /Reconnect attempt \d+\/10 in (\d+(?:\.\d+)?)ms/.exec(String(call[0])))
      .filter(Boolean)
      .map((match) => Number(match[1]));

    expect(delays).toHaveLength(10);
    expect(delays[0]).toBeGreaterThanOrEqual(1000);
    expect(delays[0]).toBeLessThanOrEqual(1250);
    expect(delays[1]).toBeGreaterThanOrEqual(2000);
    expect(delays[1]).toBeLessThanOrEqual(2500);
    expect(delays[4]).toBeGreaterThanOrEqual(16000);
    // attempts 1-5 double the base delay, so even with jitter they strictly grow
    for (let i = 1; i < 5; i++) {
      expect(delays[i]).toBeGreaterThan(delays[i - 1]);
    }
    // attempts 6-10 are all capped at a 30s base (+0-25% jitter)
    for (let i = 5; i < delays.length; i++) {
      expect(delays[i]).toBeGreaterThanOrEqual(30000);
      expect(delays[i]).toBeLessThanOrEqual(37500);
    }
  });

  it('accepts writes again after a disconnected transport reconnects', async () => {
    FakeWebTransport.readyMode = 'reject';
    const server = new StreamServer('https://stream.example.com', null, passthroughParser(), {
      reconnectBaseDelayMs: 10,
      maxReconnectAttempts: 2,
    });
    await server.connect();
    await flush();

    server.write('A');
    await vi.advanceTimersByTimeAsync(1000);
    await flush();
    expect(server.disconnected).toBe(true);
    expect(server.isConnected()).toBe(false);

    FakeWebTransport.readyMode = 'resolve';
    await server.connect();
    await flush();

    expect(server.disconnected).toBe(false);
    expect(server.connected).toBe(true);
    expect(server.reconnectAttempts).toBe(0);
    expect(server.isConnected()).toBe(true);

    const session = FakeWebTransport.instances.at(-1);
    server.write('B');
    await flush();
    expect(session.writer.write).toHaveBeenCalledWith('B');
  });

  it('drops chunks queued for the dead session instead of writing them to the new session', async () => {
    const server = await createConnectedServer({ writeStallTimeoutMs: 60000, reconnectBaseDelayMs: 10 });
    const session1 = FakeWebTransport.instances[0];
    session1.writer.write = vi.fn(() => new Promise(() => {})); // A parks in-flight

    server.write('A');
    await flush();
    server.write('B');
    server.write('C');
    await flush();

    session1.closedCtl.reject(new Error('session died'));
    await flush();
    await vi.advanceTimersByTimeAsync(100);
    await flush();

    const session2 = FakeWebTransport.instances[1];
    server.write('D');
    await flush();

    const written = session2.writer.write.mock.calls.map((call) => call[0]);
    expect(written).toEqual(['D']);
  });

  it('reconnects on inbound done and keeps reading from the new session', async () => {
    const server = await createConnectedServer({ reconnectBaseDelayMs: 10 });
    const session1 = FakeWebTransport.instances[0];

    const received = [];
    const readerPromise = server.reader((value) => received.push(Array.from(value)));
    await flush();

    session1.readController.enqueue(new Uint8Array([1]));
    await flush();
    expect(received).toEqual([[1]]);

    session1.readController.close(); // half-close -> session failure
    await flush();
    await vi.advanceTimersByTimeAsync(100);
    await flush();

    const session2 = FakeWebTransport.instances[1];
    session2.readController.enqueue(new Uint8Array([2]));
    await flush();
    expect(received).toEqual([[1], [2]]);

    await server.disconnect();
    await flush();
    await expect(readerPromise).resolves.toBeUndefined();
  });

  it('fails a connect whose session.ready never settles after connectTimeoutMs', async () => {
    FakeWebTransport.readyMode = 'hang';
    const server = new StreamServer('https://stream.example.com', null, passthroughParser(), {
      connectTimeoutMs: 100,
    });

    const connectPromise = server.connect();
    await vi.advanceTimersByTimeAsync(200);
    await connectPromise;

    expect(server.connected).toBe(false);
    expect(server.isConnected()).toBe(false);
    await expect(server.streamWriter.promise).rejects.toThrow('session.ready timed out');
  });

  it('invokes onConnected after connect and after each successful reconnect', async () => {
    const onConnected = vi.fn();
    await createConnectedServer({ onConnected, reconnectBaseDelayMs: 10 });
    expect(onConnected).toHaveBeenCalledTimes(1);

    FakeWebTransport.instances[0].closedCtl.reject(new Error('session died'));
    await flush();
    await vi.advanceTimersByTimeAsync(100);
    await flush();

    expect(FakeWebTransport.instances).toHaveLength(2);
    expect(onConnected).toHaveBeenCalledTimes(2);
  });

  it('stops the reader loop on disconnect()', async () => {
    const server = await createConnectedServer();
    const readerPromise = server.reader(() => {});
    await flush();

    await server.disconnect();
    await flush();

    await expect(readerPromise).resolves.toBeUndefined();
  });
});
