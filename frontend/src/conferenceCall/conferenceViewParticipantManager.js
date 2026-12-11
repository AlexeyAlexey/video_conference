import { html } from '@/escapeHtml.js'

export class ConferenceViewParticipantManager {
  constructor(participantsContainerId) {
    this.participantsContainerId = participantsContainerId;
    this.participantsContainer = document.getElementById(participantsContainerId);
  }

  add(participantId, name) {
    if (this.#exists(participantId)) return;

    const p = this.#createParticipant(participantId, name);

    this.participantsContainer.appendChild(p);
    this.#updateLayout();

    return this
  }

  remove(participantId) {
    const participantContainer = document.getElementById(`participantContainer:${participantId}`);

    if (participantContainer) { participantContainer.remove(); }

    this.#updateLayout();

    return this;
  }

  getVideoElement(participantId) {
    return document.getElementById(`video:${participantId}`);
  }

  renameParticipant(participantId, name) {
    if (this.#exists(participantId)) {
      const nameContainer = this.participantsContainer.querySelector(`div[id="name:${participantId}"]`);

      if (nameContainer) { nameContainer.textContent = name; };
    }

    return this
  }

  setAudioMuted(participantId, muted) {
    const badge = document.getElementById(`micOff:${participantId}`);
    if (badge) badge.classList.toggle('hidden', !muted);

    return this
  }

  setVideoMuted(participantId, muted) {
    const videoElement = this.getVideoElement(participantId);
    const overlay = document.getElementById(`videoOff:${participantId}`);

    if (videoElement) videoElement.classList.toggle('invisible', muted);
    if (overlay) overlay.classList.toggle('hidden', !muted);

    return this
  }

  #exists(participantId) {
    if (document.getElementById(`participantContainer:${participantId}`)) {
      return true
    } else {
      return false
    };
  }

  // With a single remote participant the call looks like a one to one call
  // (remote video fills the screen). With more participants it switches
  // back to the conference grid.
  #updateLayout() {
    const container = this.participantsContainer;
    if (!container) return;

    const cards = container.querySelectorAll('[id^="participantContainer:"]');
    const isSingleRemote = cards.length === 1;

    container.classList.toggle('grid', !isSingleRemote);
    container.classList.toggle('grid-cols-2', !isSingleRemote);
    container.classList.toggle('gap-4', !isSingleRemote);
    container.classList.toggle('fixed', isSingleRemote);
    container.classList.toggle('inset-0', isSingleRemote);
    container.classList.toggle('z-0', isSingleRemote);
    container.classList.toggle('bg-black', isSingleRemote);

    cards.forEach((card) => {
      const figure = card.querySelector('figure');
      card.classList.toggle('h-full', isSingleRemote);
      if (figure) {
        figure.classList.toggle('aspect-video', !isSingleRemote);
        figure.classList.toggle('h-full', isSingleRemote);
      }
    });
  }

  #createParticipant(participantId, name) {
    const displayName = name && name.trim() ? name : `Participant ${participantId}`;

    const card = document.createElement('div');
    card.className = 'card bg-base-100 shadow overflow-hidden';
    card.id = `participantContainer:${participantId}`
    card.innerHTML = html`
      <figure class="aspect-video bg-base-300 relative">
        <video id="video:${participantId}" class="w-full h-full object-cover" autoplay muted playsinline></video>
        <div id="videoOff:${participantId}"
          class="hidden absolute inset-0 flex flex-col items-center justify-center gap-1 text-white/70">
          <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="currentColor"
            class="w-8 h-8">
            <path stroke-linecap="round" stroke-linejoin="round" stroke-width="1.5"
              d="M3 3l18 18M15.75 10.5V6.75A2.25 2.25 0 0 0 13.5 4.5h-6M5.25 6.75H4.5A2.25 2.25 0 0 0 2.25 9v6A2.25 2.25 0 0 0 4.5 17.25h8.25a2.25 2.25 0 0 0 2.25-2.25V13.5l3.53 2.36c.5.34 1.17-.02 1.17-.62V8.56c0-.6-.67-.96-1.17-.62L18 9.75M9 9l6 6" />
          </svg>
          <span class="text-xs">Camera off</span>
        </div>
        <div id="name:${participantId}" data-role="name"
          class="absolute top-2 left-2 max-w-[70%] truncate rounded-full bg-black/50 px-3 py-1 text-xs font-medium text-white backdrop-blur-sm">${displayName}</div>
        <div id="micOff:${participantId}"
          class="hidden absolute top-2 right-2 rounded-full bg-black/50 p-1.5 text-white backdrop-blur-sm"
          title="Microphone off">
          <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="currentColor"
            class="w-3.5 h-3.5">
            <path stroke-linecap="round" stroke-linejoin="round" stroke-width="1.5"
              d="M3 3l18 18M15.75 10.5v-3A3.75 3.75 0 0 0 12 3.75c-.87 0-1.67.3-2.3.81M8.25 10.5v0A3.75 3.75 0 0 0 12 14.25c.65 0 1.26-.16 1.8-.44M5.25 10.5A6.75 6.75 0 0 0 12 17.25 6.75 6.75 0 0 0 18.75 10.5M12 17.25V21" />
          </svg>
        </div>
      </figure>
    `;
    return card;
  }

}
