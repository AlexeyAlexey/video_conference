import { describe, it, expect, vi, beforeEach } from 'vitest';

const { socketInstances } = vi.hoisted(() => ({ socketInstances: [] }));

vi.mock('phoenix', () => {
  class MockPush {
    constructor() { this.handlers = {}; }
    receive(status, cb) { this.handlers[status] = cb; return this; }
    trigger(status, payload) { if (this.handlers[status]) this.handlers[status](payload); }
  }

  class MockChannel {
    constructor(topic, params) {
      this.topic = topic;
      this.params = params;
      this.events = {};
      this.pushes = [];
      this.left = false;
      this.joinPush = new MockPush();
    }
    join() { return this.joinPush; }
    leave() { this.left = true; }
    on(event, cb) { this.events[event] = cb; }
    push(event, payload) { this.pushes.push({ event, payload }); }
    trigger(event, payload) { if (this.events[event]) this.events[event](payload); }
    triggerJoinOk(reply) { this.joinPush.trigger('ok', reply); }
  }

  class MockSocket {
    constructor(uri) {
      this.uri = uri;
      this.channels = [];
      this.connected = false;
      this.disconnected = false;
      socketInstances.push(this);
    }
    connect() { this.connected = true; }
    disconnect() { this.disconnected = true; }
    channel(topic, params) {
      const channel = new MockChannel(topic, params);
      this.channels.push(channel);
      return channel;
    }
  }

  return { Socket: MockSocket };
});

import { ConferenceCallSignalingServer } from './conferenceCallSignalingServer.js';

const OPTS = { uri: 'wss://example.test/socket', topic: 'shared_link_conference:abc', token: 'jwt' };

function connected(opts = {}) {
  const server = new ConferenceCallSignalingServer(OPTS, opts);
  server.connect();
  return { server, socket: socketInstances.at(-1), channel: socketInstances.at(-1).channels[0] };
}

beforeEach(() => {
  socketInstances.length = 0;
});

describe('ConferenceCallSignalingServer', () => {
  describe('constructor/connect guards', () => {
    it('does not throw on missing opts and connect() is a no-op', () => {
      const server = new ConferenceCallSignalingServer();
      expect(server.isConfigured()).toBe(false);
      expect(() => server.connect()).not.toThrow();
      expect(socketInstances).toHaveLength(0);
    });

    it('does not throw on partial opts and connect() is a no-op', () => {
      const server = new ConferenceCallSignalingServer({ uri: 'wss://x', topic: 't' });
      expect(() => server.connect()).not.toThrow();
      expect(socketInstances).toHaveLength(0);
    });
  });

  describe('connect()', () => {
    it('creates a socket with the uri and joins the topic with the token', () => {
      const { socket, channel } = connected();

      expect(socket.uri).toBe(OPTS.uri);
      expect(socket.connected).toBe(true);
      expect(channel.topic).toBe(OPTS.topic);
      expect(channel.params).toEqual({ token: OPTS.token });
    });

    it('seeds optional join params from opts', () => {
      const { channel } = connected({ participant_name: 'Ann', audio_muted: false, video_muted: true });
      expect(channel.params).toEqual({
        token: OPTS.token,
        participant_name: 'Ann',
        audio_muted: false,
        video_muted: true,
      });
    });
  });

  describe('on()/off()', () => {
    it('emits server events to subscribers', () => {
      const { server, channel } = connected();
      const cb = vi.fn();
      server.on('participant_joined', cb);

      channel.trigger('participant_joined', { participant_id: 7 });
      expect(cb).toHaveBeenCalledWith({ participant_id: 7 });
    });

    it('stops emitting after off()', () => {
      const { server, channel } = connected();
      const cb = vi.fn();
      server.on('participant_left', cb);
      server.off('participant_left', cb);

      channel.trigger('participant_left', { participant_id: 7 });
      expect(cb).not.toHaveBeenCalled();
    });

    it('supports multiple subscribers per event', () => {
      const { server, channel } = connected();
      const a = vi.fn(); const b = vi.fn();
      server.on('audio_muted', a);
      server.on('audio_muted', b);

      channel.trigger('audio_muted', { participant_id: 1 });
      expect(a).toHaveBeenCalledWith({ participant_id: 1 });
      expect(b).toHaveBeenCalledWith({ participant_id: 1 });
    });
  });

  describe('"participants" roster event', () => {
    it('emits the roster on join ok', () => {
      const { server, channel } = connected();
      const cb = vi.fn();
      server.on('participants', cb);

      const roster = [{ participant_id: 1, participant_name: 'Bob', audio_muted: false, video_muted: true }];
      channel.triggerJoinOk({ participants: roster });

      expect(cb).toHaveBeenCalledWith(roster);
    });

    it('emits an empty roster when the reply has no participants', () => {
      const { server, channel } = connected();
      const cb = vi.fn();
      server.on('participants', cb);

      channel.triggerJoinOk({});
      expect(cb).toHaveBeenCalledWith([]);
    });
  });

  describe('state push methods', () => {
    it('setName pushes participant_name_updated', () => {
      const { server, channel } = connected();
      server.setName('Ann');
      expect(channel.pushes).toContainEqual({ event: 'participant_name_updated', payload: { name: 'Ann' } });
    });

    it('setAudioMuted pushes audio_muted/audio_unmuted', () => {
      const { server, channel } = connected();
      server.setAudioMuted(true);
      server.setAudioMuted(false);
      expect(channel.pushes).toContainEqual({ event: 'audio_muted', payload: {} });
      expect(channel.pushes).toContainEqual({ event: 'audio_unmuted', payload: {} });
    });

    it('setVideoMuted pushes video_muted/video_unmuted', () => {
      const { server, channel } = connected();
      server.setVideoMuted(true);
      server.setVideoMuted(false);
      expect(channel.pushes).toContainEqual({ event: 'video_muted', payload: {} });
      expect(channel.pushes).toContainEqual({ event: 'video_unmuted', payload: {} });
    });

    it('is a no-op without a channel', () => {
      const server = new ConferenceCallSignalingServer(OPTS);
      expect(() => {
        server.setName('Ann');
        server.setAudioMuted(true);
        server.setVideoMuted(true);
      }).not.toThrow();
    });
  });

  describe('republish on every join ok', () => {
    it('repushes latest local state on each join ok', () => {
      const { server, channel } = connected();
      server.setName('Ann');
      server.setAudioMuted(true);
      server.setVideoMuted(false);
      channel.pushes.length = 0;

      channel.triggerJoinOk({ participants: [] });
      expect(channel.pushes).toEqual([
        { event: 'participant_name_updated', payload: { name: 'Ann' } },
        { event: 'audio_muted', payload: {} },
        { event: 'video_unmuted', payload: {} },
      ]);

      channel.pushes.length = 0;
      server.setAudioMuted(false);
      channel.pushes.length = 0;

      channel.triggerJoinOk({ participants: [] });
      expect(channel.pushes).toEqual([
        { event: 'participant_name_updated', payload: { name: 'Ann' } },
        { event: 'audio_unmuted', payload: {} },
        { event: 'video_unmuted', payload: {} },
      ]);
    });
  });

  describe('disconnect()', () => {
    it('leaves the channel and disconnects the socket', () => {
      const { server, socket, channel } = connected();
      server.disconnect();

      expect(channel.left).toBe(true);
      expect(socket.disconnected).toBe(true);
      expect(server.channel).toBeNull();
      expect(server.socket).toBeNull();
    });

    it('is safe when never connected', () => {
      const server = new ConferenceCallSignalingServer(OPTS);
      expect(() => server.disconnect()).not.toThrow();
    });
  });
});
