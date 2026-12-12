# conference-signaling Specification

## Purpose

Synchronizes participant presence and state across a shared-link conference: joining the signaling channel, maintaining the roster from join/leave events, and publishing each participant's name and audio/video mute state.

## Requirements

### Requirement: Signaling channel connection

The conference call SHALL connect to the signaling channel using the `signaling_server_opts` provided in the conference credentials (`uri`, `topic`, `token`), joining with the token and seeding `participant_name`, `audio_muted`, and `video_muted` join params from the local participant's current state. The connection SHALL be established when the call starts and torn down when the call ends.

#### Scenario: Join on call start

- **WHEN** the conference call starts and credentials contain `signaling_server_opts`
- **THEN** the client connects the socket and joins `topic` with `token` and the local participant's name/mute params

#### Scenario: Disconnect on call end

- **WHEN** the conference call ends
- **THEN** the channel is left and the socket disconnected before the call reports `conference-call-ended`

#### Scenario: Missing signaling credentials

- **WHEN** credentials lack `signaling_server_opts` or its `uri`/`topic`/`token`
- **THEN** the call proceeds without signaling and logs an error

### Requirement: Roster synchronization

On a successful join the client SHALL add every participant in the reply's `participants` list (each carrying `participant_id`, `participant_name`, `audio_muted`, `video_muted`) to the participant roster and view, including their name and mute state.

#### Scenario: Joining a populated room

- **WHEN** the channel join succeeds with a reply containing two existing participants
- **THEN** both appear in the participant view with their names and mute indicators applied

#### Scenario: Joining an empty room

- **WHEN** the channel join succeeds with an empty `participants` list
- **THEN** the participant view contains no remote participants

### Requirement: Participant join and leave events

The client SHALL add a remote participant when `participant_joined` arrives (payload carries the full participant map) and remove them when `participant_left` arrives with their `participant_id`.

#### Scenario: Remote participant joins

- **WHEN** a `participant_joined` event arrives with a new `participant_id`
- **THEN** that participant is added to the roster and view with the name and mute state from the payload

#### Scenario: Remote participant leaves

- **WHEN** a `participant_left` event arrives
- **THEN** that participant is removed from the roster and their card removed from the view

#### Scenario: Own events never arrive

- **WHEN** the local participant joins or changes state
- **THEN** no self-echo event is processed for the local `participant_id`

### Requirement: Participant name updates

The client SHALL display remote name changes received via `participant_name_updated`, and SHALL publish the local participant's name at join and whenever it is set.

#### Scenario: Remote name change

- **WHEN** `participant_name_updated` arrives for a known `participant_id`
- **THEN** that participant's displayed name is updated

#### Scenario: Local name set

- **WHEN** the local participant's name is set on the call
- **THEN** a `participant_name_updated` event carrying the name is pushed to the channel

### Requirement: Remote mute state display

The client SHALL show each remote participant's audio mute state on their card when `audio_muted`/`audio_unmuted` events arrive, and SHALL show their video mute state when `video_muted`/`video_unmuted` events arrive.

#### Scenario: Remote mic muted

- **WHEN** an `audio_muted` event arrives for a participant
- **THEN** their card shows a mic-off indicator until `audio_unmuted` arrives

#### Scenario: Remote camera off

- **WHEN** a `video_muted` event arrives for a participant
- **THEN** their card shows a camera-off state until `video_unmuted` arrives

### Requirement: Local mute state publication

Toggling the local microphone or camera SHALL push `audio_muted`/`audio_unmuted` or `video_muted`/`video_unmuted` respectively to the channel, in addition to toggling local capture.

#### Scenario: Mic toggled off

- **WHEN** the local participant disables audio on the call
- **THEN** an `audio_muted` event is pushed to the channel

#### Scenario: Camera toggled on

- **WHEN** the local participant enables video on the call
- **THEN** a `video_unmuted` event is pushed to the channel

### Requirement: Participant name entry

The shared-link join gate SHALL always present a join form with a participant name input before connecting — alongside the password field when the link requires one — so every participant joins with a chosen display name.

#### Scenario: Link without password

- **WHEN** a participant opens a shared link that does not require a password
- **THEN** a join form with a name input is shown and joining happens only after it is submitted

#### Scenario: Link with password

- **WHEN** a participant opens a password-protected shared link
- **THEN** the join form shows both the name input and the password field

#### Scenario: Name used at join

- **WHEN** the join form is submitted with a name
- **THEN** that name is seeded in the channel join params and published to existing participants
