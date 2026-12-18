# Spec Delta

## RENAMED Requirements

- FROM: `### Requirement: Stream servers resolved through the self stream service app`
- TO: `### Requirement: Stream credentials resolved through the self stream service app`
- FROM: `### Requirement: Credentials built from resolved connection info`
- TO: `### Requirement: Stream credentials built from the remote response`
- FROM: `### Requirement: Tokens signed with the self app's signing key`
- TO: `### Requirement: Tokens signed with the portal's signing key`

## MODIFIED Requirements

### Requirement: Stream credentials resolved through the self stream service app

For each valid request the system SHALL resolve stream connection
credentials by calling the remote `connection-credentials` endpoint on
the `host` of the stream service app marked `self`, authenticating
with that app's enabled API key secret. The request SHALL carry the
issued `participant_id` and a `keys` list holding one entry per
requested stream type — each entry's `key` SHALL be
`"conference/<stream_type>/<link_id>"`, its `country_code` the
resolved country, and its `stream_type` the requested type — so all
participants sharing a `key` and country are pinned to the same
server.

#### Scenario: Resolution uses the self app's credential

- **WHEN** a participant requests credentials and a stream service app
  is marked `self` with an enabled API key
- **THEN** the remote `connection-credentials` call is made to the
  self app's `host` with its decrypted secret

#### Scenario: One keys entry per requested stream type

- **WHEN** credentials are requested for stream types `"audio"` and
  `"video"` on link `link123`
- **THEN** the request's `keys` list carries one entry per type, each
  combining `key` `"conference/<type>/link123"` and `stream_type`
  `"<type>"` with the resolved country and the issued
  `participant_id`

#### Scenario: Same link resolves to the same servers

- **WHEN** two participants request credentials for the same shared
  link at different times and the assigned server pool is unchanged
- **THEN** each stream type's URI in both responses points at the same
  stream server for that type

### Requirement: Stream credentials built from the remote response

The system SHALL build each `stream_server_{type}_uri` (`video`,
`audio`) from the `uri` of the endpoint entry returned for that type —
the connect-ready `"https://<host>?auth_token=<token>"` address used
verbatim — and each `stream_server_{type}_server_cert_hash` from its
`cert_hash` (`null` when absent). No `event` credential is requested
or issued: `stream_server_event_uri` and
`stream_server_event_server_cert_hash` SHALL be `null`. Existing
`participant_id` and `signaling_server_opts` fields are unchanged.

#### Scenario: URIs point at each type's resolved server

- **WHEN** the remote response's video entry carries `uri`
  `"https://s1.example.com:4433?auth_token=tok1"` and the audio
  entry's `uri` `"https://s2.example.com:4433?auth_token=tok2"`
- **THEN** `stream_server_video_uri` is
  `"https://s1.example.com:4433?auth_token=tok1"` and
  `stream_server_audio_uri` is
  `"https://s2.example.com:4433?auth_token=tok2"`

#### Scenario: Server without a certificate hash

- **WHEN** an entry carries no `cert_hash`
- **THEN** that type's `stream_server_{type}_server_cert_hash` is
  `null`

#### Scenario: Token room claims keep the existing format

- **WHEN** credentials are issued for a shared link
- **THEN** each type's token carries the room claim
  `"conference/<type>/<link_id>"` — the request `key` embedded
  verbatim — pairwise distinct across the requested stream types

#### Scenario: Event fields are null

- **WHEN** conference credentials are issued
- **THEN** `stream_server_event_uri` and
  `stream_server_event_server_cert_hash` are `null`

### Requirement: Resolution failures surface an error

When the remote resolution cannot produce credentials, the request
SHALL fail instead of returning credentials for a fallback server. A
remote response reporting no available server for the resolved country
SHALL be surfaced as 422; missing `self` configuration or credential,
remote authentication failure, a malformed or incomplete success
response, and transport or other remote failures SHALL be surfaced as
503.

#### Scenario: Country with no server

- **WHEN** the remote `connection-credentials` call answers 422 for
  the resolved country
- **THEN** the conference credentials request is rejected with 422

#### Scenario: Self app not configured

- **WHEN** no stream service app is marked `self`, or the self app has
  no enabled API key
- **THEN** the conference credentials request is rejected with 503

#### Scenario: Remote unreachable

- **WHEN** the remote `connection-credentials` call fails at transport
  level or answers with another error status
- **THEN** the conference credentials request is rejected with 503

#### Scenario: Malformed success response

- **WHEN** the remote `connection-credentials` call answers 200 but an
  entry for a requested stream type is missing or carries no usable
  `uri`
- **THEN** the conference credentials request is rejected with 503

### Requirement: Tokens signed with the portal's signing key

Each `auth_token` in stream credentials SHALL be the join JWT issued
by the remote `connection-credentials` endpoint — signed by the
portal's first enabled, non-deleted signing key so that the key's
record id is the JWT `kid` header and its `algorithm` the `alg`. The
token's `room_id` claim SHALL equal the entry's `key` verbatim —
`"conference/<stream_type>/<link_id>"` — its `stream_type` claim the
entry's `stream_type`, and its `participant_id` claim the issued
`participant_id`; no `custom_params` claims are carried.

#### Scenario: Kid header identifies the app and signing key

- **WHEN** credentials are issued and the portal's first enabled
  signing key has record id `k1`
- **THEN** each stream type's `auth_token` carries `kid` `k1` in its
  JWT header

#### Scenario: Algorithm taken from the signing key

- **WHEN** the portal's first enabled signing key uses `ES256`
- **THEN** each `auth_token` is signed with `alg` `ES256` and verifies
  against that key's public half

#### Scenario: First enabled published key by insertion order

- **WHEN** the portal has several enabled signing keys
- **THEN** every stream type's `auth_token` is signed with the
  earliest-inserted enabled non-deleted key

#### Scenario: Participant identity is shared across credentials

- **WHEN** credentials are issued for a shared link
- **THEN** each stream token's `participant_id` equals the
  `participant_id` returned in the response and used by the signaling
  join token

### Requirement: Missing signing key fails credential issuance

When the portal has no enabled, non-deleted signing key or its stored
private key cannot be decrypted, the remote `connection-credentials`
call SHALL fail — surfaced to the credentials request as 503, the same
surface as any other remote failure. No credentials SHALL be issued.

#### Scenario: Self app without an enabled published signing key

- **WHEN** a participant requests credentials and the portal has no
  enabled, non-deleted signing key, so the remote
  `connection-credentials` call answers 503
- **THEN** the conference credentials request is rejected with 503

#### Scenario: Signing private key fails to decrypt

- **WHEN** the enabled signing key's stored `private_key` cannot be
  decrypted, so the remote `connection-credentials` call answers 503
- **THEN** the conference credentials request is rejected with 503
