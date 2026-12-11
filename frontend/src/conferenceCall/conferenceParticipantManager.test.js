import { describe, it, expect, vi } from 'vitest';

vi.mock('@/remoteUserPlayer.js', () => ({
  RemoteUserPlayer: class {
    constructor(videoElement) { this.videoElement = videoElement; }
    start() { this.started = true; }
    playVideo(chunk) { (this.videoChunks ||= []).push(chunk); }
    playAudio(chunk) { (this.audioChunks ||= []).push(chunk); }
  }
}));

import { ConferenceParticipantManager } from './conferenceParticipantManager.js';

function fakeView() {
  return {
    added: [],
    removed: [],
    add(id, name) { this.added.push([id, name]); },
    remove(id) { this.removed.push(id); },
    getVideoElement() { return { setAttribute() {} }; },
    renameParticipant() {},
  };
}

describe('ConferenceParticipantManager', () => {
  it('add() is a no-op for the current participant id', () => {
    const view = fakeView();
    const manager = new ConferenceParticipantManager(view, 7);

    manager.add(7, 'me');
    manager.add(8, 'other');

    expect(manager.participants.has(7)).toBe(false);
    expect(manager.participants.has(8)).toBe(true);
    expect(view.added).toEqual([[8, 'other']]);
  });

  it('lazily adds an unknown participant on media chunks', () => {
    const view = fakeView();
    const manager = new ConferenceParticipantManager(view);

    manager.playVideo(7, { body: 'chunk' });

    expect(manager.participants.has(7)).toBe(true);
    expect(manager.participants.get(7).videoChunks).toHaveLength(1);
  });

  it('does not lazily re-add a participant after remove() (browser close)', () => {
    const view = fakeView();
    const manager = new ConferenceParticipantManager(view);

    manager.add(7, 'Jane');
    manager.remove(7);
    manager.playVideo(7, { body: 'late chunk' });
    manager.playAudio(7, { body: 'late chunk' });

    expect(manager.participants.has(7)).toBe(false);
    expect(view.added).toEqual([[7, 'Jane']]);
  });

  it('suppresses lazy add after remove() even if the participant was never tracked', () => {
    const view = fakeView();
    const manager = new ConferenceParticipantManager(view);

    manager.remove(7);
    manager.playVideo(7, { body: 'late chunk' });

    expect(manager.participants.has(7)).toBe(false);
    expect(view.added).toEqual([]);
  });

  it('re-adding via add() after remove() clears the suppression (rejoin)', () => {
    const view = fakeView();
    const manager = new ConferenceParticipantManager(view);

    manager.add(7, 'Jane');
    manager.remove(7);
    manager.add(7, 'Jane');
    manager.playVideo(7, { body: 'chunk' });

    expect(manager.participants.has(7)).toBe(true);
    expect(manager.participants.get(7).videoChunks).toHaveLength(1);
  });
});
