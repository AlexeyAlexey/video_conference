# Spec Delta

## RENAMED Requirements

- FROM: `### Requirement: Calls carry a resolution country`
- TO: `### Requirement: Calls carry a stored country`
- FROM: `### Requirement: Stream servers resolved through the self stream service app`
- TO: `### Requirement: Stream credentials resolved through the self stream service app`
- FROM: `### Requirement: Credentials built from resolved connection info`
- TO: `### Requirement: Credentials built from the remote response`
- FROM: `### Requirement: Tokens signed with the self app's signing key`
- TO: `### Requirement: Tokens signed with the portal's signing key`

## MODIFIED Requirements

### Requirement: Credential requests resolve a phone call

An `outcome` request SHALL create a new phone call record for the
parties; an `income` request SHALL find the parties' pending call —
created within the pending-call window — and SHALL fail with
`call_not_found` when none exists. A request where caller and callee
are the same phone SHALL be rejected. The issued `participant_id`
SHALL be the requesting party's own phone — the caller's phone for
`outcome` and the callee's phone for `income`.

#### Scenario: Outcome request creates a call

- **WHEN** a participant requests `outcome` credentials for a callee
- **THEN** a phone call record is created and credentials are issued
  for that call

#### Scenario: Income request finds the pending call

- **WHEN** the callee requests `income` credentials while the caller's
  call is still pending
- **THEN** credentials are issued for that same call, sharing the
  caller's room claims

#### Scenario: No pending call

- **WHEN** an `income` request arrives with no pending call between the
  parties
- **THEN** the request fails with `call_not_found` and no credentials
  are issued

#### Scenario: Calling yourself

- **WHEN** a request names the same phone as caller and callee
- **THEN** the request is rejected and no call is created

#### Scenario: Outcome participant id is the caller's phone

- **WHEN** a caller requests `outcome` credentials for a callee
- **THEN** the issued `participant_id` is the caller's phone

#### Scenario: Income participant id is the callee's phone

- **WHEN** the callee requests `income` credentials for a pending call
- **THEN** the issued `participant_id` is the callee's phone

### Requirement: Calls carry a stored country

Each phone call record SHALL store a `country`. The application-level
default SHALL be `"us"` when no country is provided; a stored call
SHALL never have a null country. The credential request carries no
country parameter — stream server resolution SHALL use the `"any"`
wildcard until a stored-country source is reintroduced.

#### Scenario: Call created without a country

- **WHEN** a call is created and no country is provided by the caller
- **THEN** the call's country is `"us"`

#### Scenario: Resolution uses the wildcard country

- **WHEN** credentials are issued for a call regardless of its stored
  country
- **THEN** the resolution request carries `country_code` `"any"` for
  every requested stream type

### Requirement: Stream credentials resolved through the self stream service app

For each valid request the system SHALL resolve stream connection
credentials by calling the remote `connection-credentials` endpoint on
the `host` of the stream service app marked `self`, authenticating
with that app's enabled API key secret. The request SHALL carry the
issued `participant_id` and a `keys` list holding one entry per
requested stream type — each entry's `key` SHALL be
`"phone_call/<stream_type>/<phone_call_id>"`, its `country_code` the
resolved country, and its `stream_type` the requested type — so the
caller's and callee's separate requests resolve to the same servers.

#### Scenario: Resolution uses the self app's credential

- **WHEN** a participant requests credentials and a stream service app
  is marked `self` with an enabled API key
- **THEN** the remote `connection-credentials` call is made to the
  self app's `host` with its decrypted secret

#### Scenario: One keys entry per requested stream type

- **WHEN** credentials are requested for stream types `"audio"` and
  `"video"` on call `2345`
- **THEN** the request's `keys` list carries one entry per type, each
  combining `key` `"phone_call/<type>/2345"` and `stream_type`
  `"<type>"` with the resolved country and the issued
  `participant_id`

#### Scenario: Both directions resolve to the same servers

- **WHEN** the caller's `outcome` request and the callee's `income`
  request resolve credentials for the same call and the assigned
  server pool is unchanged
- **THEN** each stream type's URI in both responses points at the same
  stream server for that type

### Requirement: Credentials built from the remote response

The system SHALL build each `switchboard_{type}_uri` from the `uri` of
the endpoint entry returned for that type — the connect-ready
`"https://<host>?auth_token=<token>"` address used verbatim — and each
`switchboard_{type}_server_cert_hash` from its `cert_hash` (`null`
when absent).

#### Scenario: URIs point at each type's resolved server

- **WHEN** the remote response's video entry carries `uri`
  `"https://s1.example.com:4433?auth_token=tok1"` and the audio
  entry's `uri` `"https://s2.example.com:4433?auth_token=tok2"`
- **THEN** `switchboard_video_uri` is
  `"https://s1.example.com:4433?auth_token=tok1"` and
  `switchboard_audio_uri` is
  `"https://s2.example.com:4433?auth_token=tok2"`

#### Scenario: Server without a certificate hash

- **WHEN** an entry carries no `cert_hash`
- **THEN** that type's `switchboard_{type}_server_cert_hash` is `null`

#### Scenario: Token claims keep the existing format

- **WHEN** credentials are issued for a call
- **THEN** each type's token carries the room claim
  `"phone_call/<type>/<phone_call_id>"` — the request `key` embedded
  verbatim — plus `stream_type`, `participant_id`, `application_id`,
  `host`, and `exp`, with no `custom_params` claims

### Requirement: Tokens signed with the portal's signing key

Each `auth_token` in phone-call credentials SHALL be the join JWT
issued by the remote `connection-credentials` endpoint — signed by the
portal's first enabled, non-deleted signing key so that the key's
record id is the JWT `kid` header and its `algorithm` the `alg`.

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

### Requirement: Resolution failures surface an error reply

When the remote resolution cannot produce credentials, the `call` or
`income_call` channel message SHALL be answered with an error reply
instead of credentials. A remote response reporting no available
server for the resolved country SHALL surface the remote detail;
missing `self` configuration or credential, a malformed or incomplete
success response, and transport or other remote failures SHALL surface
as `service_unavailable`.

#### Scenario: Country with no server

- **WHEN** the remote `connection-credentials` call answers 422 for
  the resolved country
- **THEN** the channel request is answered with an error reply
  carrying the remote detail

#### Scenario: Self app or signing key not configured

- **WHEN** no stream service app is marked `self`, the self app has no
  enabled API key, or the remote `connection-credentials` call answers
  503 because the portal has no usable signing key
- **THEN** the channel request is answered with a
  `service_unavailable` error reply

#### Scenario: Signing private key fails to decrypt

- **WHEN** the remote `connection-credentials` call answers 503
  because the portal signing key's stored `private_key` cannot be
  decrypted
- **THEN** the channel request is answered with a
  `service_unavailable` error reply

#### Scenario: Remote unreachable

- **WHEN** the remote `connection-credentials` call fails at transport
  level or answers with another error status
- **THEN** the channel request is answered with a
  `service_unavailable` error reply

#### Scenario: Malformed success response

- **WHEN** the remote `connection-credentials` call answers 200 but an
  entry for a requested stream type is missing or carries no usable
  `uri`
- **THEN** the channel request is answered with a
  `service_unavailable` error reply
