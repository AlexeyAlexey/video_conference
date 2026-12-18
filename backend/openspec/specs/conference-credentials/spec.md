# Conference Credentials Specification

## Purpose

Issues shared-link conference credentials that route each stream type to a
stream server resolved through the stream server admin portal — pinned per
`(link, type)` so all participants of a type land on the same server —
while keeping the existing public response contract.

## Requirements

### Requirement: Shared link and password checks before resolution

The conference credentials endpoint SHALL look up the shared link by
`link_id` and enforce its password rule before resolving a stream server.
An unknown `link_id` SHALL be rejected with 404. A link whose
`password_required` is true SHALL reject a request with no `password` or a
wrong `password`; a link without a password requirement SHALL accept the
request regardless of `password`.

#### Scenario: Unknown link

- **WHEN** a request asks for credentials of a `link_id` that does not exist
- **THEN** the response is 404

#### Scenario: Password required but missing

- **WHEN** the shared link requires a password and the request carries none
- **THEN** the request is rejected and no stream server is resolved

#### Scenario: Wrong password

- **WHEN** the shared link requires a password and the request's `password`
  does not match
- **THEN** the request is rejected and no stream server is resolved

#### Scenario: Valid password resolves

- **WHEN** the shared link requires a password and the request carries the
  correct one
- **THEN** credentials are issued for that link

### Requirement: Country resolved from the shared link

The system SHALL resolve the country used for connection info from the
shared link's own settings. A shared link with no configured country
setting SHALL resolve `"us"`. The request carries no country parameter;
the link's settings are the single source of the resolution country.

#### Scenario: Link without a country setting

- **WHEN** a participant requests credentials for a shared link that has
  no country configured in its settings
- **THEN** connection info is resolved for the `"us"` country

#### Scenario: Link with a country setting

- **WHEN** a shared link's settings configure a country such as `"gb"`
- **THEN** connection info is resolved for that country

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
### Requirement: Conference credentials include signaling server connection options

Issued shared-link conference credentials SHALL include a `signaling_server_opts` map carrying the fields a client needs to join the signaling channel: `uri` — the socket endpoint of the signaling server selected by the remote `shared-link-connection-credentials` call, `topic` — the channel topic `shared_link_conference:<application_id>/<link_id>` returned by that call, and `token` — the participant's signaling join JWT.

#### Scenario: Response carries the signaling opts

- **WHEN** shared-link conference credentials are issued
- **THEN** the response includes a `signaling_server_opts` map alongside the existing stream server fields and `participant_id`

#### Scenario: Opts carry uri, topic, and token

- **WHEN** the response carries `signaling_server_opts`
- **THEN** `uri` addresses the resolved signaling server's socket endpoint, `topic` is `shared_link_conference:` suffixed with the self application's id and the request's `link_id`, and `token` is the signaling join JWT returned by the remote call

### Requirement: Signaling join token claims

The `token` in `signaling_server_opts` SHALL be the join JWT issued by the remote `shared-link-connection-credentials` endpoint — signed with the portal's enabled signing key so that the key's `algorithm` is the JWT `alg` and the key's record id is the `kid` header — carrying a `topic_prefix` claim equal to `shared_link_conference`, a `topic_postfix` claim equal to `<application_id>/<link_id>`, a `shared_link_id` claim equal to the link's `link_id`, an `application_id` claim equal to the self application's id, a `host` claim naming the resolved server, an integer `participant_id` claim equal to the issued `participant_id`, and an `exp` claim that is present and unexpired.

#### Scenario: Token verifies against the signaling public key

- **WHEN** the `token` is verified with the public half of the portal's enabled signing key
- **THEN** it carries `topic_prefix` `shared_link_conference`, `topic_postfix` `<application_id>/<link_id>`, the request's `shared_link_id` and `application_id`, the resolved server's `host`, the issued integer `participant_id`, and a future `exp`

#### Scenario: Participant identity is shared across credentials

- **WHEN** credentials are issued for a shared link
- **THEN** the signaling token's `participant_id` equals the `participant_id` used by the stream `auth_token`s and returned in the response

### Requirement: Signaling credentials resolved through the self signaling service app

For each valid request the system SHALL resolve signaling connection
credentials by calling the remote `shared-link-connection-credentials`
endpoint on the `host` of the signaling service app marked `self` on
the `shared_link_conference` channel, authenticating with that app's
enabled API key secret. The request SHALL carry the shared link's
resolved country as `country_code`, the `link_id` as `shared_link_id`,
and the issued `participant_id`.

#### Scenario: Resolution uses the self app's credential

- **WHEN** a participant requests credentials and a
  `shared_link_conference` signaling service app is marked `self` with
  an enabled API key
- **THEN** the remote `shared-link-connection-credentials` call is made
  to the self app's `host` with its decrypted secret

#### Scenario: The link's resolved country is sent

- **WHEN** a shared link's settings configure a country such as `"gb"`
- **THEN** the remote request carries `country_code` `"gb"`

#### Scenario: Link without a country resolves the wildcard

- **WHEN** the shared link has no stored country
- **THEN** the remote request carries `country_code` `"any"`

### Requirement: Signaling resolution failures surface an error

When the remote signaling resolution cannot produce credentials, the
request SHALL fail instead of returning credentials. A remote response
reporting no signaling server for the resolved country SHALL be
surfaced as 422; a missing `self` app or enabled key, remote
authentication failure, and transport or other remote failures SHALL
be surfaced as 503.

#### Scenario: Country with no signaling server

- **WHEN** the remote `shared-link-connection-credentials` call answers
  422 for the resolved country
- **THEN** the conference credentials request is rejected with 422

#### Scenario: Self signaling app not configured

- **WHEN** no `shared_link_conference` signaling service app is marked
  `self`, or the self app has no enabled API key
- **THEN** the conference credentials request is rejected with 503

#### Scenario: Remote unreachable

- **WHEN** the remote `shared-link-connection-credentials` call fails
  at transport level or answers with another error status
- **THEN** the conference credentials request is rejected with 503
