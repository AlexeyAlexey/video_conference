import { Socket } from "phoenix"

// Events pushed by the signaling server on the conference topic
// (shared_link_conference:<link_id>). The server never echoes a
// participant's own events back to them.
const SERVER_EVENTS = [
  'participant_joined',
  'participant_left',
  'participant_name_updated',
  'audio_muted',
  'audio_unmuted',
  'video_muted',
  'video_unmuted',
];

export class ConferenceCallSignalingServer {
  // signalingServerOpts: {uri, topic, token} from conference credentials.
  // opts: optional local state seeded into the channel join params —
  // {participant_name, audio_muted, video_muted}.
  constructor(signalingServerOpts = {}, opts = {}) {
    const { uri, topic, token } = signalingServerOpts || {};

    this.uri = uri || null;
    this.topic = topic || null;
    this.token = token || null;

    this.socket = null;
    this.channel = null;

    this.listeners = new Map();

    this.participantName = opts.participant_name ?? null;
    this.audioMuted = opts.audio_muted ?? null;
    this.videoMuted = opts.video_muted ?? null;
  }

  isConfigured() {
    return Boolean(this.uri && this.topic && this.token);
  }

  connect() {
    if (this.socket || this.channel) return;

    if (!this.isConfigured()) {
      console.error('Signaling server is not configured: signaling_server_opts must include uri, topic and token');
      return;
    }

    this.socket = new Socket(this.uri);
    this.socket.connect();

    const joinParams = { token: this.token };
    if (this.participantName !== null) joinParams.participant_name = this.participantName;
    if (this.audioMuted !== null) joinParams.audio_muted = this.audioMuted;
    if (this.videoMuted !== null) joinParams.video_muted = this.videoMuted;

    this.channel = this.socket.channel(this.topic, joinParams);

    // join() ok fires on the first join and on every rejoin after a
    // reconnect (phoenix.js resends the same join push), so the roster is
    // emitted and the local state republished each time.
    this.channel.join()
      .receive('ok', (reply) => {
        const participants = (reply && reply.participants) || [];
        this.#emit('participants', participants);
        this.#republishLocalState();
      })
      .receive('error', (resp) => {
        console.info('Unable to join signaling channel', resp);
      });

    for (const event of SERVER_EVENTS) {
      this.channel.on(event, (payload) => this.#emit(event, payload));
    }
  }

  disconnect() {
    if (this.channel) {
      this.channel.leave();
      this.channel = null;
    }

    if (this.socket) {
      this.socket.disconnect();
      this.socket = null;
    }
  }

  on(event, cb) {
    if (!this.listeners.has(event)) this.listeners.set(event, new Set());
    this.listeners.get(event).add(cb);

    return this;
  }

  off(event, cb) {
    const cbs = this.listeners.get(event);
    if (cbs) {
      cbs.delete(cb);
      if (cbs.size === 0) this.listeners.delete(event);
    }

    return this;
  }

  setName(name) {
    this.participantName = name;
    this.#push('participant_name_updated', { name });
  }

  setAudioMuted(muted) {
    this.audioMuted = Boolean(muted);
    this.#push(this.audioMuted ? 'audio_muted' : 'audio_unmuted', {});
  }

  setVideoMuted(muted) {
    this.videoMuted = Boolean(muted);
    this.#push(this.videoMuted ? 'video_muted' : 'video_unmuted', {});
  }

  #emit(event, payload) {
    const cbs = this.listeners.get(event);
    if (!cbs) return;
    for (const cb of cbs) cb(payload);
  }

  #push(event, payload) {
    if (this.channel) this.channel.push(event, payload);
  }

  #republishLocalState() {
    if (this.participantName !== null) {
      this.#push('participant_name_updated', { name: this.participantName });
    }
    if (this.audioMuted !== null) {
      this.#push(this.audioMuted ? 'audio_muted' : 'audio_unmuted', {});
    }
    if (this.videoMuted !== null) {
      this.#push(this.videoMuted ? 'video_muted' : 'video_unmuted', {});
    }
  }
}
