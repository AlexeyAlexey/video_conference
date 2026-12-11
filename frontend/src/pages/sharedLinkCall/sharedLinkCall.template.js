import { render, goTo, initRouter } from '@/router'
// import { ConferenceCall } from '@/conferenceCall/conferenceCall.js'
import { publicSharedLinkConferenceCredentialsApi } from '@/api/publicSharedLinkConferenceCredentialsApi.js'
import { getSharedLinkPublicInfo } from '@/api/getSharedLinkPublicInfo.js'
import { ConferenceViewParticipantManager } from '@/conferenceCall/conferenceViewParticipantManager.js'
import { ConferenceCall } from '@/conferenceCall/conferenceCall.js'
import { eventDispatcher } from '@/eventDispatcher.js'
import { html } from '@/escapeHtml.js'


export default function template(props = {}) {

  // const grid = document.getElementById('remotesGrid');
  const conferenceViewParticipantManager = new ConferenceViewParticipantManager('remotesGrid');
  const addBtn = document.getElementById('btnAddParticipant');
  const toggleCamBtn = document.getElementById('btnToggleCamera');
  const toggleMicBtn = document.getElementById('btnToggleMic');
  const hangupBtn = document.getElementById('btnHangup');
  const localMicBadge = document.getElementById('localMicBadge');
  const ariaStatus = document.getElementById('ariaStatus');
  const localVideo = document.getElementById('localVideo');
  const dockEl = document.getElementById('controlDock');
  const toggleVideoStreamBtn = document.getElementById('btnToggleVideoStream');
  const iconVideoStreamOn = document.getElementById('iconVideoStreamOn');
  const iconVideoStreamOff = document.getElementById('iconVideoStreamOff');
  const iconCamOn = document.getElementById('iconCamOn');
  const iconCamOff = document.getElementById('iconCamOff');
  const iconMicOn = document.getElementById('iconMicOn');
  const iconMicOff = document.getElementById('iconMicOff');

  let isCameraOn = false;
  let isVideoStreamOn = true;
  let isMicOn = true;
  let participantCount = 1;

  function clamp(n, min, max) { return Math.max(min, Math.min(max, n)); }

  if (localVideo) {
    let startX = 0;
    let startY = 0;
    let startLeft = 0;
    let startTop = 0;

    // place at bottom-left above dock initially
    function positionBottomLeft() {
      const rect = localVideo.getBoundingClientRect();
      const vh = window.innerHeight;
      const bottomPad = (dockEl ? dockEl.offsetHeight : 0) + 8;
      const top = vh - rect.height - bottomPad;
      localVideo.style.left = '16px';
      localVideo.style.top = clamp(top, 8, vh - rect.height - bottomPad) + 'px';
    }

    requestAnimationFrame(positionBottomLeft);

    function ensureNumericPosition() {
      const cs = window.getComputedStyle(localVideo);
      if (!cs.left || cs.left === 'auto') localVideo.style.left = localVideo.getBoundingClientRect().left + 'px';
      if (!cs.top || cs.top === 'auto') localVideo.style.top = localVideo.getBoundingClientRect().top + 'px';
    }

    function onPointerDown(e) {
      ensureNumericPosition();
      startX = e.clientX;
      startY = e.clientY;
      startLeft = parseFloat(localVideo.style.left || '0');
      startTop = parseFloat(localVideo.style.top || '0');
      localVideo.setPointerCapture(e.pointerId);
      window.addEventListener('pointermove', onPointerMove);
      window.addEventListener('pointerup', onPointerUp, { once: true });
    }

    function onPointerMove(e) {
      const dx = e.clientX - startX;
      const dy = e.clientY - startY;
      const vw = window.innerWidth;
      const vh = window.innerHeight;
      const rect = localVideo.getBoundingClientRect();
      const elW = rect.width;
      const elH = rect.height;
      const bottomPad = (dockEl ? dockEl.offsetHeight : 0) + 8;
      const maxLeft = vw - elW - 8;
      const maxTop = vh - elH - bottomPad;
      const newLeft = clamp(startLeft + dx, 8, maxLeft);
      const newTop = clamp(startTop + dy, 8, maxTop);
      localVideo.style.left = newLeft + 'px';
      localVideo.style.top = newTop + 'px';
    }

    function onPointerUp(e) {
      window.removeEventListener('pointermove', onPointerMove);
    }

    localVideo.addEventListener('pointerdown', onPointerDown);

    window.addEventListener('resize', () => {
      const rect = localVideo.getBoundingClientRect();
      const vw = window.innerWidth;
      const vh = window.innerHeight;
      const bottomPad = (dockEl ? dockEl.offsetHeight : 0) + 8;
      const maxLeft = vw - rect.width - 8;
      const maxTop = vh - rect.height - bottomPad;
      localVideo.style.left = clamp(rect.left, 8, maxLeft) + 'px';
      localVideo.style.top = clamp(rect.top, 8, maxTop) + 'px';
    });
  }

  function announce(msg) {
    if (ariaStatus) ariaStatus.textContent = msg;
  }

  eventDispatcher.subscribe('user-media-error', 'sharedLinkCall', ({ reason }) => {
    if (reason === 'denied') {
      announce('Camera and microphone access was denied. You can still see and hear other participants.');
      if (localMicBadge) localMicBadge.textContent = 'Mic unavailable';
    } else {
      announce('Camera and microphone are unavailable. You can still see and hear other participants.');
    }
  });

  function createParticipant(name) {
    const card = document.createElement('div');
    card.className = 'card bg-base-100 shadow';
    card.innerHTML = html`
      <figure class="aspect-video bg-base-300">
        <video class="w-full h-full object-cover" autoplay muted playsinline></video>
      </figure>
      <div class="card-body p-3">
        <div class="flex items-center justify-between">
          <div class="font-medium text-sm" data-role="name">${name}</div>
          <span class="badge badge-sm">Mic on</span>
        </div>
      </div>
    `;
    return card;
  }





  var conferenceCall = null;

  // --- Shared link gate: always show a join form (name, plus password when required) ---
  const gate = document.getElementById('sharedLinkGate');
  const gateLoading = document.getElementById('gateLoading');
  const gateJoin = document.getElementById('gateJoin');
  const gateError = document.getElementById('gateError');
  const gateErrorMessage = document.getElementById('gateErrorMessage');
  const gateRetryBtn = document.getElementById('gateRetryBtn');
  const joinForm = document.getElementById('sharedLinkJoinForm');
  const nameInput = document.getElementById('sharedLinkNameInput');
  const passwordField = document.getElementById('sharedLinkPasswordField');
  const passwordInput = document.getElementById('sharedLinkPasswordInput');
  const joinError = document.getElementById('sharedLinkJoinError');
  const joinSubmitBtn = document.getElementById('sharedLinkJoinSubmitBtn');
  const joinSpinner = document.getElementById('sharedLinkJoinSpinner');
  const joinBtnLabel = document.getElementById('sharedLinkJoinBtnLabel');

  let passwordRequired = false;

  function setGateState(state) {
    if (!gate) return;
    if (gateLoading) gateLoading.classList.toggle('hidden', state !== 'loading');
    if (gateJoin) gateJoin.classList.toggle('hidden', state !== 'join');
    if (gateError) gateError.classList.toggle('hidden', state !== 'error');
  }

  function hideGate() {
    if (!gate) return;
    gate.classList.add('hidden');
    gate.remove();
  }

  function showGateError(message) {
    if (gateErrorMessage) gateErrorMessage.textContent = message;
    setGateState('error');
  }

  function setJoinLoading(loading) {
    if (joinSubmitBtn) joinSubmitBtn.disabled = loading;
    if (joinSpinner) joinSpinner.classList.toggle('hidden', !loading);
    if (joinBtnLabel) joinBtnLabel.textContent = loading ? 'Joining…' : 'Join';
  }

  function showJoinError(message) {
    if (!joinError) return;
    joinError.textContent = message;
    joinError.classList.toggle('hidden', !message);
  }

  function joinConference(credentials, participantName) {
    conferenceCall = new ConferenceCall(
      credentials,
      participantName,
      conferenceViewParticipantManager,
      localVideo
    );

    conferenceCall.start();

    if (isVideoStreamOn) { conferenceCall.enableVideoStream() };
    conferenceCall.enableAudio();

    hideGate();
  }

  function fetchCredentials(password, participantName) {
    const params = { link_id: props.link_id };
    if (password) params.password = password;
    return publicSharedLinkConferenceCredentialsApi(params).then((credentials) => {
      joinConference(credentials, participantName);
    });
  }

  function checkSharedLinkInfo() {
    setGateState('loading');
    getSharedLinkPublicInfo({ link_id: props.link_id }).then((info) => {
      passwordRequired = Boolean(info && info.password_required);
      if (passwordField) passwordField.classList.toggle('hidden', !passwordRequired);
      if (passwordInput) passwordInput.value = '';

      setGateState('join');
      if (nameInput) nameInput.focus();
    }).catch((e) => {
      console.error(e);
      showGateError('Unable to load the shared link. Please check your connection and try again.');
    });
  }

  if (joinForm) {
    joinForm.addEventListener('submit', (event) => {
      event.preventDefault();
      showJoinError('');

      const participantName = nameInput ? nameInput.value.trim() : '';
      if (!participantName) {
        showJoinError('Please enter your name.');
        return;
      }

      const password = passwordInput ? passwordInput.value : '';
      if (passwordRequired && !password) {
        showJoinError('Please enter the password.');
        return;
      }

      setJoinLoading(true);
      fetchCredentials(password, participantName).catch((e) => {
        console.error(e);
        setJoinLoading(false);
        const msg = (e && e.message) ? e.message : 'Invalid password. Please try again.';
        showJoinError(msg.charAt(0).toUpperCase() + msg.slice(1));
      });
    });
  }

  if (gateRetryBtn) {
    gateRetryBtn.addEventListener('click', () => checkSharedLinkInfo());
  }

  checkSharedLinkInfo();


  function updateToggleUI(btn, iconOn, iconOff, isOn) {
    if (!btn) return;
    btn.setAttribute('aria-pressed', String(isOn));
    btn.classList.toggle('btn-ghost', !isOn);
    if (iconOn && iconOff) {
      iconOn.classList.toggle('hidden', !isOn);
      iconOff.classList.toggle('hidden', isOn);
    }
  }

  function toggleVideoStream(btn, iconOn, iconOff, isOn) {
    isOn = !isOn;
    updateToggleUI(btn, iconOn, iconOff, isOn);
    if (isOn) {
      if (conferenceCall) { conferenceCall.enableVideoStream() };
    } else {
      if (conferenceCall) { conferenceCall.disableVideoStream() };

    }
    // announce(isOn ? 'Camera on' : 'Camera off');
    return isOn;
  }

  function toggleVideo(btn, iconOn, iconOff, isOn) {
    isOn = !isOn;
    updateToggleUI(btn, iconOn, iconOff, isOn);
    if (isOn) {
      if (conferenceCall) { conferenceCall.enableVideo() };
    } else {
      if (conferenceCall) { conferenceCall.disableVideo() };

    }
    // announce(isOn ? 'Camera on' : 'Camera off');
    return isOn;
  }

  if (toggleCamBtn) {
    toggleCamBtn.addEventListener('click', () => {
      isCameraOn = toggleVideo(toggleCamBtn, iconCamOn, iconCamOff, isCameraOn);
    });
  }

  if (toggleVideoStreamBtn) {
    toggleVideoStreamBtn.addEventListener('click', () => {
      isVideoStreamOn = toggleVideoStream(toggleVideoStreamBtn, iconVideoStreamOn, iconVideoStreamOff, isVideoStreamOn);
    });
  }

  if (toggleMicBtn) {
    toggleMicBtn.addEventListener('click', () => {
      isMicOn = !isMicOn;
      toggleMicBtn.setAttribute('aria-pressed', String(isMicOn));
      toggleMicBtn.classList.toggle('btn-ghost', !isMicOn);
      if (localMicBadge) localMicBadge.textContent = isMicOn ? 'Mic on' : 'Mic off';
      if (iconMicOn && iconMicOff) {
        iconMicOn.classList.toggle('hidden', !isMicOn);
        iconMicOff.classList.toggle('hidden', isMicOn);
      }
      if (isMicOn) {
        if (conferenceCall) { conferenceCall.enableAudio() };
      } else {
        if (conferenceCall) { conferenceCall.disableAudio() };

      }
      announce(isMicOn ? 'Microphone on' : 'Microphone off');
    });
  }


  if (addBtn) {
    addBtn.addEventListener('click', () => {
      // participantCount += 1;
      // conferenceViewParticipantManager.add(participantCount, 'Participant ' + participantCount)

      // const p = createParticipant('Participant ' + participantCount);
      // grid.appendChild(p);
      // announce('Participant added');

      if (conferenceCall) { conferenceCall.setParticipantName("ddddddd") };
    });
  }

  if (hangupBtn) {
    hangupBtn.addEventListener('click', () => {
      window.location.href = 'index.html';
    });
  }

}