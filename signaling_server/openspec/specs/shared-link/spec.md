# shared-link Specification

## Purpose

Authorizes participant access to shared-link conference channels via JWT and relays participant presence and media-state events between connected participants of a conference.

## Requirements

### Requirement: JWT authorization at channel join
Joining `shared_link_conference:<shared_link_id>` SHALL require a JWT in the join payload. The server MUST verify the signature against the configured public key, require an `exp` claim that is present and not expired, require a `topic_prefix` claim equal to `"shared_link_conference:"`, require a `shared_link_id` claim equal to the topic's link id, and require an integer `participant_id` claim. Any verification failure SHALL reject the join with `%{reason: "unauthorized"}`.

#### Scenario: Valid token joins
- **WHEN** a client joins `shared_link_conference:abc` with a JWT signed by the trusted key, carrying `topic_prefix: "shared_link_conference:"`, `shared_link_id: "abc"`, a `participant_id`, and a future `exp`
- **THEN** the join succeeds and the channel is assigned the token's `participant_id`

#### Scenario: Token for a different topic prefix
- **WHEN** the JWT's `topic_prefix` claim is missing or does not equal `"shared_link_conference:"`
- **THEN** the join is rejected with `%{reason: "unauthorized"}`

#### Scenario: Token for a different shared link
- **WHEN** the JWT's `shared_link_id` claim does not equal the link id in the topic
- **THEN** the join is rejected with `%{reason: "unauthorized"}`

#### Scenario: Expired or missing expiration
- **WHEN** the JWT's `exp` is in the past, or the token carries no `exp` claim
- **THEN** the join is rejected with `%{reason: "unauthorized"}`

#### Scenario: Bad signature or malformed token
- **WHEN** the token is malformed, or signed by a key other than the configured one
- **THEN** the join is rejected with `%{reason: "unauthorized"}`

#### Scenario: Missing token or participant_id
- **WHEN** the join payload has no token, or the token lacks a `participant_id` claim
- **THEN** the join is rejected with `%{reason: "unauthorized"}`

#### Scenario: Optional param is invalid
- **WHEN** the join payload carries an optional param (e.g. `participant_name`, `audio_muted`, `video_muted`) whose value has the wrong type, or a `participant_name` longer than 150 characters
- **THEN** the join is rejected with `%{reason: "unauthorized"}`

### Requirement: Join reply contains the current participant roster
On a successful join, the server SHALL return the roster of already-connected participants in the join reply — each entry carrying `participant_id`, `participant_name`, `audio_muted`, and `video_muted`. The joining participant SHALL NOT appear in its own roster.

#### Scenario: Join an empty conference
- **WHEN** a participant joins a conference with no connected participants
- **THEN** the join reply's `participants` list is empty

#### Scenario: Join a conference with participants
- **WHEN** a participant joins a conference where others are already connected
- **THEN** the join reply lists each existing participant with its id, name, and mute state, and excludes the joiner itself

### Requirement: Participant join and leave notifications
After a successful join the server SHALL broadcast `participant_joined` with the new participant's roster entry (`participant_id`, `participant_name`, `audio_muted`, `video_muted`) to the other participants. When a participant disconnects for any reason, the server SHALL broadcast `participant_left` with that `participant_id` to the remaining participants.

#### Scenario: Others notified on join
- **WHEN** a participant successfully joins a conference
- **THEN** every other connected participant receives `participant_joined` with the new participant's roster entry

#### Scenario: Others notified on disconnect
- **WHEN** a connected participant disconnects, including a non-clean exit such as a crashed or killed channel process
- **THEN** every remaining participant receives `participant_left` with that `participant_id`

#### Scenario: Shared participant_id across connections
- **WHEN** the same `participant_id` holds more than one connection (e.g. a token reused in two tabs) and one connection ends
- **THEN** `participant_left` is broadcast only when the last connection for that `participant_id` ends

### Requirement: Participant state events are rebroadcast
Client pushes `participant_name_updated`, `audio_muted`, `audio_unmuted`, `video_muted`, and `video_unmuted` SHALL be rebroadcast to the other conference participants with the sender's `participant_id` injected. The sender SHALL NOT receive its own event back.

#### Scenario: Name is relayed
- **WHEN** a participant pushes `participant_name_updated` with a name
- **THEN** every other participant receives `participant_name_updated` carrying the sender's `participant_id` and the name

#### Scenario: Name exceeding the length limit is rejected
- **WHEN** a participant pushes `participant_name_updated` with a name longer than 150 characters
- **THEN** the push is replied with an error, the name is not rebroadcast, and the roster is not updated

#### Scenario: Mute state is relayed
- **WHEN** a participant pushes `audio_muted`, `audio_unmuted`, `video_muted`, or `video_unmuted`
- **THEN** every other participant receives the same event carrying the sender's `participant_id`, and the sender's own client receives nothing

### Requirement: Participant state persists in the conference roster
The server SHALL maintain each conference's roster with per-participant state (`participant_name`, `audio_muted`, `video_muted`) so that participants who join later receive the current state of those already connected.

#### Scenario: Late joiner sees current state
- **WHEN** a participant joined and set its name and mute state before a second participant joins
- **THEN** the second participant's join-reply roster shows that participant's current name and mute flags

#### Scenario: Roster state seeded from join params
- **WHEN** a participant joins with a join payload carrying optional params such as `participant_name`, `audio_muted`, or `video_muted`
- **THEN** the participant's roster entry is initialized with those values, so later joiners see them in their join reply

#### Scenario: Roster is discarded when the conference empties
- **WHEN** the last participant of a conference disconnects
- **THEN** the conference's roster state is released and a later join starts with a fresh roster

### Requirement: JWT public key is configured via environment
The public key used to verify join JWTs SHALL be read from the `JWT_PUBLIC_KEY` environment variable at runtime. Without a configured key, no join can be authorized.

#### Scenario: Key is taken from the environment
- **WHEN** the server starts with `JWT_PUBLIC_KEY` set to a PEM public key
- **THEN** join JWTs are verified against that key

#### Scenario: Key is not configured
- **WHEN** the server runs without `JWT_PUBLIC_KEY`
- **THEN** every join attempt is rejected as unauthorized
