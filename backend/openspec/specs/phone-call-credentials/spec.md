# Phone Call Credentials Specification

## Purpose

Issues per-participant stream credentials for a phone call: each
requested stream type is resolved to a stream server through the self
stream service app, and each `auth_token` is a JWT signed by the self
app's signing key. Credentials are requested per direction over the
phone channel — the caller on `call`, the callee on `income_call`.

## Requirements

### Requirement: Credential requests resolve a phone call

An `outcome` request SHALL create a new phone call record for the
parties; an `income` request SHALL find the parties' pending call —
created within the pending-call window — and SHALL fail with
`call_not_found` when none exists. A request where caller and callee
are the same phone SHALL be rejected. The issued `participant_id` SHALL
be the caller's phone for `outcome` and the callee's phone for
`income`.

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

### Requirement: Calls carry a resolution country

Each phone call record SHALL store a `country` that is the single
source of the `country_code` used for stream server resolution. The
application-level default SHALL be `"us"` when no country is provided;
a stored call SHALL never have a null country. The credential request
carries no country parameter.

#### Scenario: Call created without a country

- **WHEN** a call is created and no country is provided by the caller
- **THEN** the call's country is `"us"` and resolution uses
  `country_code` `"us"`

### Requirement: Stream servers resolved through the self stream service app

For each valid request the system SHALL resolve connection info by
calling the remote `connection-info` endpoint on the `host` of the
stream service app marked `self`, authenticating with that app's
enabled API key secret. The request SHALL carry one `keys` entry per
requested stream type — the `key` combining the `phone_call_id` and the
stream type, the `country_code` set to the call's stored country — so
the caller's and callee's separate requests resolve to the same
servers.

#### Scenario: Resolution uses the self app's credential

- **WHEN** a participant requests credentials and a stream service app
  is marked `self` with an enabled API key
- **THEN** the remote `connection-info` call is made to the self app's
  `host` with its decrypted secret and a `keys` list holding one entry
  per stream type, each combining the `phone_call_id` and the type with
  the call's country

#### Scenario: Both directions resolve to the same servers

- **WHEN** the caller's `outcome` request and the callee's `income`
  request resolve credentials for the same call and the assigned server
  pool is unchanged
- **THEN** each stream type's URI in both responses points at the same
  stream server for that type

### Requirement: Credentials built from resolved connection info

Each `switchboard_{type}_uri` SHALL be built from the resolved entry's
`url` joined with `/{type}?auth_token={token}`, and each
`switchboard_{type}_server_cert_hash` from its `cert_hash` (`null`
when absent). Token claims SHALL keep the existing format, including
`from_host_id` and `to_host_id` inside `custom_params`.

#### Scenario: URIs point at each type's resolved server

- **WHEN** connection info resolves the audio entry's `url` to
  `https://s1.example.com:4433` and the video entry's to
  `https://s2.example.com:4433`
- **THEN** the audio URI starts with `https://s1.example.com:4433/` and
  the video URI with `https://s2.example.com:4433/`, each carrying an
  `auth_token` query param

#### Scenario: Server without a certificate hash

- **WHEN** an entry carries no `cert_hash`
- **THEN** that type's `switchboard_{type}_server_cert_hash` is `null`

#### Scenario: Token claims keep the existing format

- **WHEN** credentials are issued for a call
- **THEN** each type's token carries the room claim
  `phone_call/#{type}/#{called_at}/#{phone_call_id}` and
  `custom_params` holding `from_host_id`, `from`, `to_host_id`, `to`,
  `direction`, `called_at`, and `phone_call_id`

### Requirement: Tokens signed with the self app's signing key

Each `auth_token` in phone-call credentials SHALL be a JWT signed with
the self stream service app's first enabled published signing key
(`key_id` present, ordered by `inserted_at`): the JWT `kid` header
SHALL be `<application_id>/<key_id>` — the self app's `id` followed by
the signing key's `key_id` — and the key's `algorithm` SHALL be the
JWT `alg`.

#### Scenario: Kid header identifies the app and signing key

- **WHEN** credentials are issued and the self app's enabled published
  signing key has `key_id` `k1`
- **THEN** each stream type's `auth_token` carries `kid`
  `<application_id>/k1` in its JWT header

#### Scenario: Algorithm taken from the signing key

- **WHEN** the self app's enabled published signing key uses `ES256`
- **THEN** each `auth_token` is signed with `alg` `ES256` and verifies
  against that key's public half

#### Scenario: First enabled published key by insertion order

- **WHEN** the self app has several enabled published signing keys
- **THEN** tokens are signed with the one having the earliest
  `inserted_at`

### Requirement: Resolution failures surface an error reply

When the remote resolution cannot produce connection info, the `call`
or `income_call` channel message SHALL be answered with an error reply
instead of credentials. A remote response reporting no available
server for the call's country SHALL surface the remote detail; missing
`self` configuration, credential, signing key, decrypt failure, and
transport or other remote failures SHALL surface as
`service_unavailable`.

#### Scenario: Country with no server

- **WHEN** the remote `connection-info` call answers 422 for the call's
  country
- **THEN** the channel request is answered with an error reply
  carrying the remote detail

#### Scenario: Self app or signing key not configured

- **WHEN** no stream service app is marked `self`, the self app has no
  enabled API key, or it has no enabled signing key with a `key_id`
- **THEN** the channel request is answered with a
  `service_unavailable` error reply

#### Scenario: Signing private key fails to decrypt

- **WHEN** the enabled signing key's stored `private_key` cannot be
  decrypted
- **THEN** the channel request is answered with a
  `service_unavailable` error reply

#### Scenario: Remote unreachable

- **WHEN** the remote `connection-info` call fails at transport level
  or answers with another error status
- **THEN** the channel request is answered with a
  `service_unavailable` error reply
