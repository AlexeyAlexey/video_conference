# shared-link Specification

## Purpose

Authorizes participant access to shared-link conference channels via JWT and relays participant presence and media-state events between connected participants of a conference.

## Requirements

### Requirement: JWT authorization at channel join
Joining `shared_link_conference:<application_id>/<shared_link_id>` SHALL
require a JWT in the join payload. The server MUST resolve the signing
key via the token's `kid` header, verify the signature against that
key's material and declared algorithm, require an `exp` claim that is
present and not expired, require a `topic_prefix` claim equal to
`"shared_link_conference"`, require a `topic_postfix` claim equal to the
joined topic suffix and to `application_id/shared_link_id` recomposed
from the `application_id` and `shared_link_id` claims, require binary
`application_id` and `shared_link_id` claims, require an integer
`participant_id` claim, and require a `host` claim equal to the
configured server host. Any verification failure SHALL reject the join
with `%{reason: "unauthorized"}`.

#### Scenario: Valid token joins
- **WHEN** a client joins `shared_link_conference:app-1/abc` with a JWT
  signed by the private half of the key its `kid` resolves to, carrying
  `topic_prefix: "shared_link_conference"`,
  `topic_postfix: "app-1/abc"`, `application_id: "app-1"`,
  `shared_link_id: "abc"`, a `participant_id`, a `host` equal to the
  configured server host, and a future `exp`
- **THEN** the join succeeds and the channel is assigned the token's
  `participant_id`

#### Scenario: Token for a different topic prefix
- **WHEN** the JWT's `topic_prefix` claim is missing or does not equal
  `"shared_link_conference"`
- **THEN** the join is rejected with `%{reason: "unauthorized"}`

#### Scenario: Token for a different shared link
- **WHEN** the JWT's `topic_postfix` claim does not equal the joined
  topic suffix
- **THEN** the join is rejected with `%{reason: "unauthorized"}`

#### Scenario: Claims inconsistent with topic_postfix
- **WHEN** the JWT's `topic_postfix` claim does not equal
  `application_id/shared_link_id` recomposed from the token's own
  `application_id` and `shared_link_id` claims
- **THEN** the join is rejected with `%{reason: "unauthorized"}`

#### Scenario: Expired or missing expiration
- **WHEN** the JWT's `exp` is in the past, or the token carries no `exp`
  claim
- **THEN** the join is rejected with `%{reason: "unauthorized"}`

#### Scenario: Bad signature or malformed token
- **WHEN** the token is malformed, or signed by a key other than the one
  its `kid` resolves to
- **THEN** the join is rejected with `%{reason: "unauthorized"}`

#### Scenario: Missing token or participant_id
- **WHEN** the join payload has no token, or the token lacks a
  `participant_id` claim
- **THEN** the join is rejected with `%{reason: "unauthorized"}`

#### Scenario: Token bound to a different server
- **WHEN** the JWT's `host` claim is missing or does not equal the
  configured server host
- **THEN** the join is rejected with `%{reason: "unauthorized"}`

#### Scenario: Optional param is invalid
- **WHEN** the join payload carries an optional param (e.g.
  `participant_name`, `audio_muted`, `video_muted`) whose value has the
  wrong type, or a `participant_name` longer than 150 characters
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

### Requirement: Use the kid header as the public key id
The system SHALL extract the `kid` value from the JWT protected header
and use it as the public key id for key resolution, without splitting
or otherwise interpreting its content. A token without a `kid`, or
with a non-binary `kid`, SHALL be rejected.

#### Scenario: kid selects the verification key
- **WHEN** a join presents a JWT whose header `kid` is `key-1`
- **THEN** the system uses `key-1` as the public key id for key
  resolution

#### Scenario: token without kid is rejected
- **WHEN** a join presents a JWT with no `kid` header
- **THEN** the join is rejected without contacting the admin portal

#### Scenario: kid content is used verbatim
- **WHEN** a join presents a JWT whose `kid` contains a `/` or other
  separator characters
- **THEN** the entire `kid` value is used as the public key id — it is
  not split — and resolution succeeds or fails on that whole value

### Requirement: Fetch public keys from the signaling server admin portal
The system SHALL request the public key from the admin portal's
signaling-server public-key endpoint, passing the public key id as the
`public_key_id` query parameter and the configured signaling server API
key in the `X-API-Key` header. The response's `key` and `algorithm`
fields SHALL be used for signature verification.

#### Scenario: successful fetch returns key material
- **WHEN** the portal responds 200 with a `key` and `algorithm` for
  the requested `public_key_id`
- **THEN** the system uses that key material and algorithm to verify
  the token

#### Scenario: portal error rejects the join
- **WHEN** the portal responds with a non-200 status or is
  unreachable
- **THEN** the join is rejected

### Requirement: Verify the signature with the fetched key
The system SHALL verify the JWT signature using the fetched public key
and the algorithm the portal declares for it, not a hardcoded
algorithm.

#### Scenario: valid signature authenticates
- **WHEN** a JWT is signed by the private half of the key returned for
  its `kid`, using that key's declared algorithm
- **THEN** the signature verifies

#### Scenario: invalid signature rejects
- **WHEN** the JWT signature does not verify against the fetched key
  and algorithm
- **THEN** the join is rejected

#### Scenario: non-RS256 key verifies
- **WHEN** the portal returns an `ES256` or `EdDSA` key and the token
  is signed accordingly
- **THEN** the signature verifies

### Requirement: Cache fetched keys with a short TTL
The system SHALL cache successful key fetches keyed by the full `kid`
for a short TTL, SHALL NOT cache failed lookups, and SHALL refetch
once an entry expires. A key disabled in the portal SHALL stop
verifying within the TTL.

#### Scenario: warm cache avoids a portal request
- **WHEN** a second token with the same `kid` arrives within the TTL
- **THEN** the cached key is used without contacting the portal again

#### Scenario: expired entry is refetched
- **WHEN** a token arrives after the cached entry's TTL elapsed
- **THEN** the system fetches the key from the portal again

#### Scenario: failures are not cached
- **WHEN** a portal fetch fails and a subsequent token with the same
  `kid` arrives
- **THEN** the system attempts the fetch again

#### Scenario: disabled key stops verifying within TTL
- **WHEN** a cached key is disabled in the portal
- **THEN** tokens under that `kid` are rejected no later than the TTL
  after the last successful fetch

### Requirement: Conferences are namespaced by application
The conference a join lands in SHALL be keyed by the full topic suffix
`application_id/shared_link_id`, so identical `shared_link_id` values
under different applications resolve to distinct conferences with
separate rosters.

#### Scenario: same link id in different apps stays isolated
- **WHEN** participants join `shared_link_conference:app-1/abc` and
  `shared_link_conference:app-2/abc`
- **THEN** they land in different conferences and neither roster lists
  the other's participants

### Requirement: No fallback to pre-kid credentials
The system SHALL reject tokens that carry no `kid` header — including
all tokens minted under the old claim layout — and SHALL NOT fall back
to an environment-variable public key.

#### Scenario: legacy token without kid is rejected
- **WHEN** a join presents a token that has no `kid` header, even if it
  is otherwise well-formed under the old claim layout
- **THEN** the join is rejected

### Requirement: Connection configuration is required at boot
The system SHALL require `SIGNALING_ADMIN_URL`,
`SIGNALING_ADMIN_API_KEY`, and `SIGNALING_SERVER_HOST` to be set; a
missing or empty value at boot SHALL prevent startup. The admin URL
locates the portal, the API key authenticates this server as a
signaling-server credential, and the server host is the value join
tokens' `host` claim is checked against.

#### Scenario: missing admin URL prevents startup
- **WHEN** `SIGNALING_ADMIN_URL` is unset or empty at boot
- **THEN** the application fails to start

#### Scenario: missing API key prevents startup
- **WHEN** `SIGNALING_ADMIN_API_KEY` is unset or empty at boot
- **THEN** the application fails to start

#### Scenario: missing server host prevents startup
- **WHEN** `SIGNALING_SERVER_HOST` is unset or empty at boot
- **THEN** the application fails to start
