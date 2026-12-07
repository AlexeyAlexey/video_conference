import pcmPlayerProcessorUrl from './pcm-player-processor.js?&url'
import { CircularQueue } from '@/circularQueue.js';

// Queues encoded audio chunks and submits them to a WebCodecs AudioDecoder.
//
// Backpressure: when the decoder's internal queue (decodeQueueSize) reaches
// maxDecodeQueue, chunks are skipped instead of submitted. Opus frames decode
// independently, so no resync is needed - the next chunk under budget decodes
// normally. droppedCount tracks skipped chunks since the last reset()
// (observability only; nothing consumes it yet).
export class AudioChunkDecoder {
  constructor({ audioContext = null, maxDecodeQueue = 20, maxRecoveries = 5 } = {}, maxQueue = 50) {
    this.ctx = audioContext || null;
    this.node = null;
    this.decoder = null;
    this.initialized = false;
    this.configured = false;
    this.processing = false;

    this.maxQueue = maxQueue;             // input queue capacity (pending chunks before decode)
    this.maxDecodeQueue = maxDecodeQueue; // cap on decoder.decodeQueueSize before chunks are skipped
    this.droppedCount = 0;                // chunks skipped since last reset()
    this.lastConfig = null;               // last applied decoder config, reused for recovery
    this.maxRecoveries = maxRecoveries;   // bound on consecutive recovery attempts (circuit breaker)
    this.consecutiveRecoveries = 0;       // recoveries since the last decoded AudioData
    this.deadLogged = false;              // dead/unavailable state logged once per transition
    this.circularQueue = new CircularQueue(maxQueue);
  }

  async init() {
    if (!this.ctx) {
      this.ctx = new (window.AudioContext || window.webkitAudioContext)({ sampleRate: 48000 });
    }
    if (!this.ctx.audioWorklet) throw new Error('AudioWorklet unsupported');

    if (!this.initialized) {
      // Load the PCM player processor
      // await this.ctx.audioWorklet.addModule(new URL('./pcm-player-processor.js', import.meta.url));
      await this.ctx.audioWorklet.addModule(pcmPlayerProcessorUrl);

      this.node = new AudioWorkletNode(this.ctx, 'pcm-player');
      this.node.connect(this.ctx.destination);

      this.initialized = true;
      if (this.ctx.state === 'suspended') {
        try { await this.ctx.resume(); } catch { }
      }
    }
  }

  configure(config) {
    if (this.decoder) {
      try { this.decoder.flush(); } catch { }
      try { this.decoder.close(); } catch { }
      this.decoder = null;
    }
    const self = this;
    this.decoder = new AudioDecoder({
      output(audioData) {
        self.consecutiveRecoveries = 0;
        try {
          const ch = audioData.numberOfChannels;
          const frames = audioData.numberOfFrames;
          const format = 'f32';
          const planes = [];
          for (let i = 0; i < ch; i++) {
            const buf = new Float32Array(frames);
            audioData.copyTo(buf, { planeIndex: i, format });
            planes.push(buf);
          }
          // Post to worklet; transfer underlying buffers
          const transfer = planes.map(p => p.buffer);
          self.node?.port.postMessage({ type: 'push', frames, channels: planes.length, planes }, transfer);
        } catch { }
        try { audioData.close(); } catch { }
      },
      error(e) { console.error('AudioDecoder error:', e); }
    });
    try {
      this.decoder.configure({
        codec: config.codec ?? 'opus',
        sampleRate: config.sampleRate ?? 48000,
        numberOfChannels: config.numberOfChannels ?? 2,
        description: config.description,
      });
      this.configured = true;
      this.lastConfig = config;
    } catch (e) {
      console.error('AudioDecoder configure failed:', e);
      this.configured = false;
    }
  }

  async _pump() {
    if (this.processing) return;
    this.processing = true;
    try {
      while (!this.circularQueue.isEmpty()) {
        const decodedChunk = this.circularQueue.dequeue();
        this.process(decodedChunk);
        await Promise.resolve();
      }
    } finally {
      this.processing = false;
      if (!this.circularQueue.isEmpty()) this._pump();
    }
  }

  process(data) {
    // A decode error permanently closes the decoder; rebuild it lazily here
    // with the last applied config, bounded by the recovery budget. Opus frames
    // decode independently, so no resync is needed after reconfiguring.
    if (this.decoder?.state === 'closed' &&
        this.lastConfig && this.consecutiveRecoveries < this.maxRecoveries) {
      this.consecutiveRecoveries++;
      console.warn(`AudioDecoder closed; recovering (${this.consecutiveRecoveries}/${this.maxRecoveries})`);
      this.configure(this.lastConfig);
    }

    if (!this.decoder || this.decoder.state !== 'configured') {
      // decoder === null (init pending or after reset()), closed without a
      // config to re-apply, or recovery budget exhausted: drop, count, log once
      this.droppedCount++;
      if (!this.deadLogged) {
        this.deadLogged = true;
        if (this.decoder && this.consecutiveRecoveries >= this.maxRecoveries) {
          console.error(`AudioDecoder dead; recovery budget exhausted (${this.maxRecoveries}), dropping chunks`);
        } else {
          console.log('audio decoder is not configured, dropping chunks');
        }
      }
      return;
    }
    this.deadLogged = false;

    const queueSize = this.decoder.decodeQueueSize ?? 0;
    if (queueSize >= this.maxDecodeQueue) {
      // opus frames decode independently; skip this one, no resync needed
      this.droppedCount++;
      return;
    }
    try {

      const u8 = (data.body instanceof Uint8Array) ? data.body : new Uint8Array(data.body);
      const chunk = new EncodedAudioChunk({ type: 'key', timestamp: Number(data.ts || 0), data: u8 });

      this.decoder.decode(chunk);
    } catch (e) {
      console.error('audio decode submit failed:', e);
      this.droppedCount++;
    }
  }

  enqueue(decodedChunk) {
    this.circularQueue.enqueue(decodedChunk);
    this._pump();
  }

  async reset() {
    try { await this.decoder?.flush(); } catch { }
    try { this.decoder?.close(); } catch { }
    this.decoder = null;
    try { this.node?.disconnect(); } catch { }
    this.node = null;
    try { await this.ctx?.close(); } catch { }
    this.ctx = null;
    this.initialized = false;
    this.configured = false;

    this.circularQueue = new CircularQueue(this.maxQueue);
    this.processing = false;
    this.droppedCount = 0;
    this.lastConfig = null;
    this.consecutiveRecoveries = 0;
    this.deadLogged = false;
  }
}

