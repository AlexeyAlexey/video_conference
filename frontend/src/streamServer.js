import { StreamMessageParser } from "@/streamMessageParser.js"
import { CircularQueue } from '@/circularQueue.js';

// import { HealthCheck } from '@/healthCheck.js';

// TODO add health check to reload connection ?

export class StreamServer {
  constructor(uri, streamServerCertHash, streamParser = null, opts = {}) {
    this.streamServer = null;
    this.streamServerCertHash = streamServerCertHash;
    this.uri = uri;
    this.streamParser = streamParser || new StreamMessageParser(1024 * 1024);
    this.opts = opts;

    this.maxWriterQueue = opts.maxWriterQueue || 15
    this.writeStallTimeoutMs = opts.writeStallTimeoutMs || 3000
    this.connectTimeoutMs = opts.connectTimeoutMs || 8000
    this.reconnectBaseDelayMs = opts.reconnectBaseDelayMs || 1000
    this.reconnectMaxDelayMs = opts.reconnectMaxDelayMs || 30000
    this.maxReconnectAttempts = opts.maxReconnectAttempts || 10

    this.connected = false;
    this.reconnecting = false;
    this.reconnectPromise = null;
    this.disconnected = false;
    this.pumping = false;
    this.reconnectAttempts = 0;
    this.reconnectDelay = 0;
    this.sessionGeneration = 0;
    this.recentReconnectionTimeAttempt = null;

    this.streamWriter = Promise.withResolvers();
    this.streamReader = Promise.withResolvers();
    this.unidirectionalStreamWriter = Promise.withResolvers();
    this.unidirectionalStreamReader = Promise.withResolvers();
    this.sessionAbort = Promise.withResolvers();

    this.writerQueue = new CircularQueue(this.maxWriterQueue);

    // this.healthCheck = new HealthCheck('stream writer 1');
  }

  isConnected() {
    return this.connected;
  }

  // Rejects every pending stream promise with a sentinel error so waiters
  // parked on a replaced session wake up, then installs fresh promises.
  #resetStreamPromises() {
    const error = new Error('stream session replaced');
    error.sessionReplaced = true;

    const resolversList = [
      this.streamWriter,
      this.streamReader,
      this.unidirectionalStreamWriter,
      this.unidirectionalStreamReader,
      this.sessionAbort,
    ];

    for (const resolvers of resolversList) {
      resolvers.reject(error);
      resolvers.promise.catch(() => {});
    }

    this.streamWriter = Promise.withResolvers();
    this.streamReader = Promise.withResolvers();
    this.unidirectionalStreamWriter = Promise.withResolvers();
    this.unidirectionalStreamReader = Promise.withResolvers();
    this.sessionAbort = Promise.withResolvers();
  }

  _cleanup() {
    this.sessionGeneration += 1;
    if (this.streamServer) {
      this.streamServer.close();
      this.streamServer = null;
    }
    this.writerQueue.clear();
    this.#resetStreamPromises();
    if (this.streamParser) {
      this.streamParser.reset();
    }
  }

  async connect() {
    if (this.connected) return;

    this.disconnected = false;
    this.#resetStreamPromises();

    try {
      if (this.streamServerCertHash) {
        // console.info("serverCertificateHashes is set for WebTransportStreamConnection")
        // When self signed certificate is used
        this.streamServer = new WebTransport(this.uri, {
          serverCertificateHashes: [
            {
              algorithm: "sha-256",
              value: this.#hexToBytes(this.streamServerCertHash)
            }
          ]
        });
      } else {
        this.streamServer = new WebTransport(this.uri);
      }

      const session = this.streamServer;
      session.closed
        .then(() => this.#handleSessionClosed(session))
        .catch((error) => this.#handleSessionClosed(session, error));

      await this.#withTimeout(this.streamServer.ready, this.connectTimeoutMs, 'session.ready timed out');

      const streamServerStream = await this.#withTimeout(
        this.streamServer.createBidirectionalStream(),
        this.connectTimeoutMs,
        'createBidirectionalStream timed out'
      );


      const writer = streamServerStream.writable.getWriter();
      this.streamWriter.resolve(writer);

      const streamReaderStream = streamServerStream.readable.pipeThrough(
        new TransformStream({
          transform: (chunk, controller) => {
            this.streamParser.transform(chunk, controller);
          }
        })
      );

      const reader = streamReaderStream.getReader()
      this.streamReader.resolve(reader)

      if (this.opts.initUnidirectionalStreamWriter === true) {
        await this.#initUnidirectionalStreamWriter();

      };

      if (this.opts.initUnidirectionalStreamReader === true) {
        await this.#initUnidirectionalStreamReader();

      };

      console.info(`connected to ${this.uri}`);

      this.connected = true;
      this.reconnectAttempts = 0;

      try {
        this.opts.onConnected?.();
      } catch (e) {
        console.error(`onConnected callback error: ${e}`);
      }

      this.#pumpWriter();


    } catch (error) {
      this.connected = false;

      const resolversList = [
        this.streamWriter,
        this.streamReader,
        this.unidirectionalStreamWriter,
        this.unidirectionalStreamReader,
      ];

      for (const resolvers of resolversList) {
        resolvers.reject(error);
        resolvers.promise.catch(() => {});
      }
    }
  }

  #handleSessionClosed(session, error) {
    if (session !== this.streamServer) return;
    if (this.disconnected || this.reconnecting) return;

    this.#reconnect(`Stream session closed unexpectedly${error ? `. Error: ${error}` : ''}`);
  }

  #hexToBytes(hexString) {
    const cleanHex = hexString.replace(/[:\s]/g, '');
    const bytes = new Uint8Array(cleanHex.length / 2);
    for (let i = 0; i < cleanHex.length; i += 2) {
      bytes[i / 2] = parseInt(cleanHex.substring(i, i + 2), 16);
    }
    return bytes;
  }

  async #initUnidirectionalStreamWriter() {
    const stream = await this.streamServer.createUnidirectionalStream();

    const writer = stream.getWriter();

    this.unidirectionalStreamWriter.resolve(writer);

    return true;

  }

  async #initUnidirectionalStreamReader() {
    const stream = await this.streamServer.incomingUnidirectionalStreams;

    // const streamReader = stream.pipeThrough(
    //   new TransformStream(this.streamParser)
    // );

    const streamReader = stream;

    const reader = streamReader.getReader();

    console.log(reader)

    this.unidirectionalStreamReader.resolve(reader);

    return true;

  }

  // Rejects if `promise` does not settle within `ms`.
  #withTimeout(promise, ms, label) {
    let timer;
    const timeout = new Promise((_, reject) => {
      timer = setTimeout(
        () => reject(new Error(`${label} after ${ms}ms`)),
        ms
      );
    });
    return Promise.race([promise, timeout]).finally(() => clearTimeout(timer));
  }

  // Rejects if `promise` does not settle within writeStallTimeoutMs.
  #withWriteStallTimeout(promise, label) {
    return this.#withTimeout(promise, this.writeStallTimeoutMs, `${label} stalled`);
  }

  async #pumpWriter() {
    if (this.pumping) return;
    this.pumping = true;

    try {
      while (!this.writerQueue.isEmpty()) {
        if (this.disconnected || this.reconnecting) break;

        const generation = this.sessionGeneration;
        const data = this.writerQueue.dequeue();

        try {
          const writer = await this.streamWriter.promise;
          if (generation !== this.sessionGeneration) continue;

          await this.#withWriteStallTimeout(
            Promise.race([writer.ready, this.sessionAbort.promise]),
            'writer.ready'
          );
          await this.#withWriteStallTimeout(
            Promise.race([writer.write(data), this.sessionAbort.promise]),
            'writer.write'
          );
        } catch (error) {
          if (error?.sessionReplaced || generation !== this.sessionGeneration) break;

          if (this.reconnecting === false && this.disconnected === false) {
            await this.#reconnect(`Cannot write. Reconnecting... Error: ${error}`);
          }
          break;
        }
      }
    } finally {
      this.pumping = false;
    }

    if (!this.writerQueue.isEmpty() && !this.disconnected && !this.reconnecting) {
      this.#pumpWriter();
    }
  }

  write(data) {
    if (this.disconnected) return;

    this.writerQueue.enqueue(data);
    this.#pumpWriter();
  }

  async unidirectionalWrite(data) {
    if (this.disconnected) return;

    try {
      const writer = await this.unidirectionalStreamWriter.promise;

      await writer.write(data);
    } catch (error) {
      if (error?.sessionReplaced) return;

      if (this.reconnecting === false && this.disconnected === false) {
        await this.#reconnect(`Cannot write to unidirectionalWrite. Reconnecting... Error: ${error}`);
      }
    }
  }


  async reader(callback) {
    while (!this.disconnected) {
      const generation = this.sessionGeneration;
      try {
        const reader = await this.streamReader.promise;
        if (generation !== this.sessionGeneration) continue;

        const { value, done } = await Promise.race([reader.read(), this.sessionAbort.promise]);

        if (this.disconnected) break;
        if (generation !== this.sessionGeneration) continue;

        if (done) {
          await this.#reconnect('Inbound stream ended unexpectedly. Reconnecting...');
          continue;
        }

        callback(value);
      } catch (error) {
        if (this.disconnected) break;
        if (error?.sessionReplaced || generation !== this.sessionGeneration) continue;
        await this.#reconnect(`Cannot read. Reconnecting... Error: ${error}`);
      }
    }

  }

  async unidirectionalReader(callback) {
    while (!this.disconnected) {
      const generation = this.sessionGeneration;
      try {
        const reader = await this.unidirectionalStreamReader.promise;
        if (generation !== this.sessionGeneration) continue;

        const { value: stream, done } = await reader.read();

        if (this.disconnected) break;
        if (generation !== this.sessionGeneration) continue;
        if (done) break;

        this.#handleIncomingUnidirectionalStream(stream, callback)
      } catch (error) {
        if (this.disconnected) break;
        if (error?.sessionReplaced || generation !== this.sessionGeneration) continue;
        await this.#reconnect(`Cannot read from unidirectionalReader. Reconnecting... Error: ${error}`);
      }
    }

  }

  async #handleIncomingUnidirectionalStream(stream, callback) {
    const streamReader = stream.pipeThrough(
      new TransformStream({
        transform: (chunk, controller) => {
          this.streamParser.transform(chunk, controller);
        }
      })
    );

    const reader = streamReader.getReader(); // This is your unidirectionalStreamReader

    try {
      while (true) {
        const { value, done } = await reader.read();

        if (done) {
          console.info("Incoming Unidirectional Stream is finished by server.");
          break;
        }

        callback(value)
        // 'value' is a Uint8Array
      }
    } catch (err) {
      if (this.reconnecting === false && this.disconnected === false) {
        await this.#reconnect(`Cannot read from unidirectionalReader. Reconnecting... Error: ${err}`);
      }

      console.error("Stream read error:", err);
    } finally {
      reader.releaseLock();
    }
  }

  // Returns the in-flight reconnect promise so callers can await recovery.
  #reconnect(reason) {
    if (this.disconnected) return Promise.resolve();
    if (this.reconnecting) return this.reconnectPromise;

    this.reconnecting = true;
    this.connected = false;

    console.error(`Reconnecting reason: ${reason}`);
    this.recentReconnectionTimeAttempt = Date.now();

    this.reconnectPromise = (async () => {
      try {
        while (this.reconnectAttempts < this.maxReconnectAttempts) {
          this.reconnectAttempts += 1;
          this._cleanup();

          const backoff = Math.min(
            this.reconnectBaseDelayMs * 2 ** (this.reconnectAttempts - 1),
            this.reconnectMaxDelayMs
          );
          this.reconnectDelay = backoff + backoff * Math.random() * 0.25;
          console.error(`Reconnect attempt ${this.reconnectAttempts}/${this.maxReconnectAttempts} in ${this.reconnectDelay}ms`);

          await new Promise(resolve => setTimeout(resolve, this.reconnectDelay));
          if (this.disconnected) return;

          await this.connect();
          if (this.connected) return;
        }

        if (!this.disconnected) {
          this.disconnected = true;
          console.error(`Giving up reconnecting after ${this.reconnectAttempts} attempts`);
        }
      } finally {
        this.reconnecting = false;
      }
    })();

    return this.reconnectPromise;
  }

  async disconnect(reason = "disconnected", code = 0) {
    this.disconnected = true;
    this.connected = false;

    this.writerQueue.clear();
    this.#resetStreamPromises();

    if (this.streamServer) {
      await this.streamServer.close({
        closeCode: code,
        reason: reason
      });
    }
  }


}
