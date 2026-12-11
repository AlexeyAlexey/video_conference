# Tasks

## 1. ConferenceCallSignalingServer class

- [x] 1.1 Create `src/conferenceCall/conferenceCallSignalingServer.js` storing `uri`/`topic`/`token` from `signaling_server_opts`; `connect()` builds `new Socket(uri)`, joins `socket.channel(topic, {token, participant_name?, audio_muted?, video_muted?})`, and `disconnect()` leaves the channel and disconnects the socket. Verify: module imports cleanly and guards missing/invalid opts without throwing.
- [x] 1.2 Implement per-event `on(event, cb)` / `off(event, cb)` subscription over `Map<event, Set<cb>>`, wire `channel.on(...)` for `participant_joined`, `participant_left`, `participant_name_updated`, `audio_muted`, `audio_unmuted`, `video_muted`, `video_unmuted`, and emit a `"participants"` event on every join `ok` with the reply roster. Verify: `conferenceCallSignalingServer.test.js` covers emit/subscribe/unsubscribe and roster emission with a mocked phoenix channel.
- [x] 1.3 Add push methods `setName(name)`, `setAudioMuted(bool)`, `setVideoMuted(bool)` that `channel.push` `participant_name_updated`/`audio_(un)muted`/`video_(un)muted`, track the latest local state, and republish all of it on every join `ok` (covers reconnects). Verify: tests assert correct channel pushes on method calls and on a second join `ok`.

## 2. Participant view + manager support

- [x] 2.1 Add `setAudioMuted(participantId, muted)` (mic badge on the card) and `setVideoMuted(participantId, muted)` (camera-off state on the video element) to `ConferenceViewParticipantManager`. Verify: badge/indicator appears and clears for a rendered participant card.
- [x] 2.2 Set `ConferenceParticipantManager.currentParticipantId` (constructor arg or setter) so `add()` can exclude the local participant. Verify: adding a participant with the current id is a no-op.

## 3. ConferenceCall wiring

- [x] 3.1 Construct `ConferenceCallSignalingServer` from `credentials.signaling_server_opts`, set `currentParticipantId` from `credentials.participant_id`, connect in `start()`, disconnect in `end()`. Verify: socket connects and channel joins on start; leave + socket disconnect happen on `end()`.
- [x] 3.2 Subscribe to signaling events: `"participants"` → reconcile roster (add listed, remove absent); `participant_joined` → `participantManager.add(participant_id, participant_name)`; `participant_left` → `remove`; `participant_name_updated` → add-if-missing + `renameParticipant`; `audio_muted`/`audio_unmuted`/`video_muted`/`video_unmuted` → new view mute methods. Verify: each event produces the expected roster/view change.
- [x] 3.3 Route local toggles through signaling: `setParticipantName` → `signalingServer.setName`; `enableAudio`/`disableAudio` → `setAudioMuted(false/true)`; `enableVideo`/`disableVideo` → `setVideoMuted(false/true)`; pass `participant_name`/`audio_muted`/`video_muted` join params seeded from initial name + `opts.audioEnabled`/`cameraEnabled`. Verify: toggles push the matching channel events.
- [x] 3.4 Remove event-stream usage: `initEventStream`, `startEventReading`, `#sendEvent`, `#processEvent`, `streamServerEventUri`/`streamServerEventCertHash` fields and their `eventStream` connect/disconnect calls. Leave `encodeEvent`/`decodeConferenceEventChunk` utils untouched. Verify: no `eventStream` references remain in `conferenceCall.js`; `npm test` passes.

## 4. Shared-link join form + credentials

- [x] 4.1 Add a participant name input to the gate so the join form always shows (name always, password only when `password_required`); submit gathers name (+password) and calls `fetchCredentials`, passing the name into `joinConference`/`ConferenceCall`. Verify: no-password link shows the name form instead of auto-joining; password link shows both fields; entered name reaches the channel join params.
- [x] 4.2 Update `publicSharedLinkConferenceCredentialsApi` doc comment to document `signaling_server_opts` (`uri`/`topic`/`token`) and `participant_id` response fields. Verify: comment matches the actual backend response shape.

## 5. Integration verification

- [x] 5.1 Run `npm test` — all tests pass including the new `conferenceCallSignalingServer.test.js`.
- [ ] 5.2 Manual smoke check against a live signaling server: two participants join the same link, see each other's card/name, mute and camera-off indicators propagate, and a leaving participant's card disappears.
