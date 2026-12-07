import { CircularQueue } from '@/circularQueue.js';
import { HealthCheck } from '@/healthCheck.js';


// Queues encoded video chunks and submits them to a WebCodecs VideoDecoder.
//
// Backpressure: when the decoder's internal queue (decodeQueueSize) reaches
// maxDecodeQueue, delta chunks are dropped instead of submitted. A dropped
// delta breaks the VP8 reference chain, so the decoder then enters resync
// mode and drops every delta until the next keyframe resynchronizes the
// stream. Keyframes are always submitted - they resync by themselves.
// droppedCount tracks dropped chunks since the last reset() (observability
// only; nothing consumes it yet).
export class VideoChunkDecoder {
  constructor({ videoElement, writable, maxQueue = 50, maxDecodeQueue = 8, lossRate = 0, maxRecoveries = 5 }) {
    this.videoElement = videoElement || null;
    this.externalWritable = writable || null;
    this.lossRate = lossRate;
    this.decoder = null;
    this.trackGen = null;
    this.writer = null;

    this.maxQueue = maxQueue;             // input queue capacity (pending chunks before decode)
    this.maxDecodeQueue = maxDecodeQueue; // cap on decoder.decodeQueueSize before deltas are dropped
    this.circularQueue = new CircularQueue(maxQueue);
    this.processing = false;
    this.resync = false;                  // true while dropping deltas until the next keyframe
    this.droppedCount = 0;                // chunks dropped since last reset()
    this.lastConfig = null;               // last applied decoder config, reused for recovery
    this.maxRecoveries = maxRecoveries;   // bound on consecutive recovery attempts (circuit breaker)
    this.consecutiveRecoveries = 0;       // recoveries since the last decoded output frame
    this.deadLogged = false;              // dead/unavailable state logged once per transition
    this.healthCheckInputVideo = new HealthCheck('VideoChunkDecoder input video stream');

  }

  configure(config) {
    try {
      if (this.decoder) {
        try {
          if (this.decoder?.state !== 'closed') {
            this.decoder.flush();
          }
        } catch { }
        try { this.decoder.close(); } catch { }
        this.decoder = null;
      }
      if (!this.externalWritable) {
        try { this.writer?.close(); } catch { }
        this.writer = null;
        try { this.trackGen?.stop?.(); } catch { }
        this.trackGen = new MediaStreamTrackGenerator({ kind: 'video' });
        const decodedStream = new MediaStream([this.trackGen]);
        if (this.videoElement) {
          try { this.videoElement.srcObject = decodedStream; } catch { }
          try { this.videoElement.play?.(); } catch { }
        }
        this.writer = this.trackGen.writable.getWriter();
      } else {
        this.writer = this.externalWritable;
      }

      const self = this;
      this.decoder = new VideoDecoder({
        output(frame) {
          self.consecutiveRecoveries = 0;
          try {
            const w = self.writer;
            if (w) {
              const f = frame;
              w.write(f)
                .then(() => { try { f.close(); } catch { } })
                .catch(() => { try { f.close(); } catch { } });
            } else {
              frame.close();
            }
          } catch {
            try { frame.close(); } catch { }
          }
        },
        error(e) { console.warn('Decoder error:', e); }
      });
      this.decoder.configure(config);
      this.lastConfig = config;
      // A freshly configured decoder has no reference frame: a delta submitted
      // first would close it with a decode error. Resync until a keyframe.
      this.resync = true;
    } catch (e) {
      console.warn('Decoder configure failed:', e);
    }
  }

  async _pump() {
    if (this.processing) return;
    this.processing = true;
    try {
      while (!this.circularQueue.isEmpty()) {
        const decodedChunk = this.circularQueue.dequeue();
        if (decodedChunk === null) {
          console.log('decodedChunk is null');
          continue;
        }
        this.healthCheckInputVideo.update();
        this.process(decodedChunk);
        await Promise.resolve();
      }
    } finally {
      this.processing = false;
      if (!this.circularQueue.isEmpty()) this._pump();
    }
  }

  // enqueue(data, { timestamp = 0, isDelta = false, seq = 0 } = {}) {
  enqueue(decodedChunk) {
    // if (this.queue.length >= this.maxQueue) {
    //   if (decodedChunk.isDelta) return;
    //   this.queue = [];
    // }
    if (this.resync && decodedChunk.type !== 'key') {
      this.droppedCount++;
      return;
    }
    if (this.circularQueue.enqueue(decodedChunk)) {
      // queued chunks now reference a dropped frame; wait for a keyframe
      this.resync = true;
    }
    this._pump();
  }

  process(decodedChunk) {
    try {
      // A decode error permanently closes the decoder; rebuild it lazily here
      // with the last applied config, bounded by the recovery budget. The fresh
      // decoder resynchronizes on the next keyframe via the resync gate.
      if (this.decoder?.state === 'closed' &&
        this.lastConfig && this.consecutiveRecoveries < this.maxRecoveries) {
        this.consecutiveRecoveries++;
        console.warn(`Decoder closed; recovering (${this.consecutiveRecoveries}/${this.maxRecoveries})`);
        this.configure(this.lastConfig);
        this.resync = true;
      }

      if (this.decoder && this.decoder.state === 'configured') {
        this.deadLogged = false;
        if (this.resync && decodedChunk.type !== 'key') {
          this.droppedCount++;
          return;
        }
        const queueSize = this.decoder.decodeQueueSize ?? 0;
        if (queueSize >= this.maxDecodeQueue && decodedChunk.type !== 'key') {
          // dropping a delta breaks the reference chain; resync on next keyframe
          this.resync = true;
          this.droppedCount++;
          return;
        }
        let evc;
        try {
          evc = new EncodedVideoChunk({ type: decodedChunk.type, timestamp: decodedChunk.ts, data: decodedChunk.body });
        } catch (ctorErr) {
          console.debug('Failed to construct EncodedVideoChunk from bytes', ctorErr);
          evc = null;
        }
        if (evc) {
          this.decoder.decode(evc);
          this.resync = false;
        }
      } else {
        // decoder === null (never configured or after reset()), closed without a
        // config to re-apply, or recovery budget exhausted: drop, count, log once
        this.droppedCount++;
        if (!this.deadLogged) {
          this.deadLogged = true;
          if (this.decoder && this.consecutiveRecoveries >= this.maxRecoveries) {
            console.error(`Decoder dead; recovery budget exhausted (${this.maxRecoveries}), dropping chunks`);
          } else {
            console.log('decoder is not configured, dropping chunks');
          }
        }
      }
    } catch (e) {
      console.debug('decode submit failed:', e);
      this.droppedCount++;
    }
  }

  reset() {
    try { this.decoder?.flush(); } catch { }
    try { this.decoder?.close(); } catch { }
    this.decoder = null;
    if (!this.externalWritable) {
      try { this.writer?.close(); } catch { }
      this.writer = null;
      try { this.trackGen?.stop?.(); } catch { }
      this.trackGen = null;
      if (this.videoElement) {
        try { this.videoElement.srcObject = null; } catch { }
      }
    } else {
      this.writer = null;
    }
    this.circularQueue = new CircularQueue(this.maxQueue);
    this.processing = false;
    this.resync = false;
    this.droppedCount = 0;
    this.lastConfig = null;
    this.consecutiveRecoveries = 0;
    this.deadLogged = false;
  }

}

// const config = {
//   codec: 'avc1.42001E',
//   description: avcConfigBuffer, // Uint8Array/ArrayBuffer with avcC
//   codedWidth: 1280,
//   codedHeight: 720,
//   hardwareAcceleration: 'prefer-hardware',
//   optimizeForLatency: true
// };
// const config = {
//   codec: 'vp8',
//   codedWidth: 1280,
//   codedHeight: 720,
//   hardwareAcceleration: 'prefer-software',
//   optimizeForLatency: true
// };
// <script type="module">
//   import { VideoChunkDecoder } from './decoder.js';

//   const dec = new VideoChunkDecoder({ videoElement: document.getElementById('decoded') });

//   // When you receive config (e.g., from remote server)
//   dec.configure(decoderConfig);

//   // When you receive a chunk (e.g., Uint8Array body, headers carry ts/keyframe)
//   dec.enqueue(u8, { timestamp: Number(ts), isDelta: keyframe === false, seq });
// </script>