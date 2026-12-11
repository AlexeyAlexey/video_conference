# Design

## Context

See proposal.md — Why. The backend's `conference_credentials` response now
carries `signaling_server_opts` (`uri`, `topic`, `token`) plus the local
`participant_id`. The signaling server is a Phoenix Channels endpoint
(`shared_link_conference:<link_id>`) that replies to join with the current
roster and pushes `participant_joined` / `participant_left` /
`participant_name_updated` / `audio_muted` / `audio_unmuted` /
`video_muted` / `video_unmuted` — never echoing a participant's own events
back to them. The frontend already depends on the `phoenix` JS client
(`managerWS`).

## Goals / Non-Goals

**Goals:**

- A `ConferenceCallSignalingServer` class owning the socket + channel
  lifecycle, exposing per-event subscription and state-push methods.
- `ConferenceCall` as the sole subscriber: roster seeding, join/leave,
  rename, and remote mute indicators.
- Local toggles (mic/camera/name) publish signaling events.
- Event-stream usage removed from `ConferenceCall`.
- Always-shown join form with a real name input on the shared-link page.

**Non-Goals:**

- Deleting event encode/decode utils or the `stream_server_event_*`
  credential fields (deprecated but left in place).
- Signaling-server or backend changes.
- Signal handling on pages other than `sharedLinkCall`.
- DataChannel/WebTransport signaling for media — streams stay untouched.

## Decisions

### `ConferenceCallSignalingServer` shape

`new ConferenceCallSignalingServer(signalingServerOpts, opts)` stores
`uri`/`topic`/`token` from the credentials and builds lazily on
`connect()`:

```
connect():
  socket = new Socket(uri)
  socket.connect()
  channel = socket.channel(topic, {
    token, participant_name?, audio_muted?, video_muted?
  })
  channel.join()
    .receive("ok",  ({participants}) => emit roster + republish local state)
    .receive("error", ...)
  channel.on(<each server event>) -> emit(event, payload)
```

Subscription is a per-event `on(event, cb)` / `off(event, cb)` over a
`Map<event, Set<cb>>`, mirroring the server's wire event names plus a
`"participants"` pseudo-event fired on every join `ok` with the roster.

- **Why `on()` over `eventDispatcher`:** 1:1 relationship with
  `ConferenceCall`; keeps conference-scoped events off the global bus and
  makes teardown a matter of dropping one object. `eventDispatcher`
  remains for genuinely cross-page events (`income-call`, ...).
- **Why the wire names are preserved:** zero translation between server
  protocol and client API; `ConferenceCall` maps payloads to
  `participantManager`/`viewParticipantManager` calls.

### Republish local state after every successful join

`channel.join().receive("ok")` fires on first join *and* every auto-rejoin
after a reconnect (phoenix.js handles backoff/rejoin for free). On each
`ok` the client pushes its current name and mute states
(`participant_name_updated`, `audio_(un)muted`, `video_(un)muted`) so the
room converges after missed messages — the class tracks the latest local
state internally.

### Roster reconcile on each join `ok`

Every `ok` emits `"participants"` with the full roster. `ConferenceCall`
reconciles: adds listed participants (dedup is already in
`participantManager.add`) and removes tracked participants absent from
the roster — covering `participant_left` events missed during a reconnect
gap.

### Self-identification

`participantManager.currentParticipantId` is set from the credentials'
`participant_id`. The server already suppresses self-echo, so this mainly
fixes the never-assigned field and guards `add()` against any future
self-referential payload.

### View mute indicators

`ConferenceViewParticipantManager` gains
`setAudioMuted(participantId, bool)` (mic badge on the card) and
`setVideoMuted(participantId, bool)` (camera-off state on the video
element). Local toggles update their own UI exactly as today — no
signaling round-trip, since the server never echoes.

### Event-stream removal is ConferenceCall-only

`initEventStream`, `startEventReading`, `#sendEvent`, `#processEvent`,
and the `stream_server_event_*` fields are removed from
`ConferenceCall`; `encodeEvent`/`decodeConferenceEventChunk` util files
remain untouched per scope.

### Join gate becomes a form

`sharedLinkCall` replaces auto-join with a join form: name input always,
password field when `password_required`. The entered name flows into
`ConferenceCall` → join params + post-join publish.

## Risks / Trade-offs

- **Join JWT has `exp` — a long call that reconnects after expiry fails
  rejoin.** → Mitigation: none client-side in this change; surfaced as a
  known limitation. A token-refresh endpoint is a future backend task.
- **Protocol key inconsistency:** roster/`participant_joined` use
  `participant_name`, but `participant_name_updated` payloads use `name`.
  → Handled explicitly in the event mapping; documented in code.
- **Mute-state staleness during reconnect gaps:** a remote who toggles
  mute while we are offline keeps their old indicator after we rejoin.
  → Roster reconcile applies `audio_muted`/`video_muted` from the fresh
  roster on every join `ok`.
- **Optional join params are validated server-side**; a bad seed param
  rejects the whole join as `unauthorized`. → Only send
  `participant_name`/`audio_muted`/`video_muted` with correct types
  (boolean flags derived from actual capture state).

## Migration Plan

Backend and signaling server already ship the new credential shape.
Frontend degrades gracefully: without `signaling_server_opts` the call
still runs (media streams unaffected), just without signaling. No flag or
staged rollout needed; rollback is a revert of this change.
