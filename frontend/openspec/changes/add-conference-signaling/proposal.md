# Proposal

## Why

Conference participants currently discover each other only when media chunks
arrive (lazy add in `ConferenceParticipantManager`), and name/leave events ride
a binary WebTransport event stream that is deprecated. The backend now issues a
dedicated signaling channel (`signaling_server_opts` in the conference
credentials) that carries the participant roster and presence/state events —
the frontend needs a client for it so participants see who is in the call and
each other's name/mute state in real time.

## What Changes

- Add `ConferenceCallSignalingServer` (`src/conferenceCall/`) — wraps a Phoenix
  `Socket` + channel built from `signaling_server_opts` (`uri`, `topic`,
  `token`), exposes per-event `on(event, cb)` subscription (no
  `eventDispatcher`), and pushes name/mute state to the channel.
- `ConferenceCall` connects the signaling client in `start()`, disconnects in
  `end()`, subscribes to roster/join/leave/name/mute events, and pushes local
  name/mute changes through it.
- **Remove** all event-stream usage from `ConferenceCall` (`initEventStream`,
  `startEventReading`, `#sendEvent`, `#processEvent`, `stream_server_event_*`
  plumbing). Event encoding/decoding util files stay untouched.
- `ConferenceViewParticipantManager` gains audio/video mute indicator methods
  so remote mute state is visible on participant cards.
- `ConferenceParticipantManager` records `currentParticipantId` from the
  credentials' `participant_id`.
- Shared-link call page: replace the auto-join flow with an always-shown join
  form carrying a real participant-name input (plus password when required).
- Update `publicSharedLinkConferenceCredentialsApi` docs for
  `signaling_server_opts` + `participant_id` response fields.

## Capabilities

### New Capabilities

- `conference-signaling`: participant presence and state synchronization for
  shared-link conferences — joining the signaling channel, receiving the
  roster and join/leave/name/mute events, and publishing the local
  participant's name and audio/video mute state.

### Modified Capabilities

<!-- None: media-decoding is unaffected. -->

## Impact

- `src/conferenceCall/conferenceCallSignalingServer.js` (new) +
  `conferenceCallSignalingServer.test.js` (new)
- `src/conferenceCall/conferenceCall.js` — signaling wiring, event-stream
  removal, credentials/`participant_id` handling
- `src/conferenceCall/conferenceViewParticipantManager.js` — mute badges
- `src/conferenceCall/conferenceParticipantManager.js` — `currentParticipantId`
- `src/pages/sharedLinkCall/sharedLinkCall.template.{js,html}` — name input +
  join form flow
- `src/api/publicSharedLinkConferenceCredentialsApi.js` — doc comment
- Depends on backend `signaling_server_opts` credentials and the
  `shared_link_conference:*` channel protocol in `signaling_server`
- Uses the existing `phoenix` npm dependency — no new packages
