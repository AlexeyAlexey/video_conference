# Spec Delta

## ADDED Requirements

### Requirement: Use the kid header as the public key id
The system SHALL extract the `kid` value from the JWT protected header
and use it as the public key id for key resolution, without splitting
or otherwise interpreting its content. A token without a `kid`, or
with a non-binary `kid`, SHALL be rejected.

#### Scenario: kid selects the verification key
- **WHEN** a connection presents a JWT whose header `kid` is `key-1`
- **THEN** the system uses `key-1` as the public key id for key
  resolution

#### Scenario: token without kid is rejected
- **WHEN** a connection presents a JWT with no `kid` header
- **THEN** the connection is rejected without contacting the admin
  portal

#### Scenario: kid content is used verbatim
- **WHEN** a connection presents a JWT whose `kid` contains a `/` or
  other separator characters
- **THEN** the entire `kid` value is used as the public key id — it is
  not split — and resolution succeeds or fails on that whole value

## MODIFIED Requirements

### Requirement: Fetch public keys from the stream server admin portal
The system SHALL request the public key from the admin portal's
stream-server public-key endpoint, passing the public key id as the
`public_key_id` query parameter and the configured stream server API
key in the `X-API-Key` header. The response's `key` and `algorithm`
fields SHALL be used for signature verification.

#### Scenario: successful fetch returns key material
- **WHEN** the portal responds 200 with a `key` and `algorithm` for
  the requested `public_key_id`
- **THEN** the system uses that key material and algorithm to verify
  the token

#### Scenario: portal error rejects the connection
- **WHEN** the portal responds with a non-200 status or is
  unreachable
- **THEN** the connection is rejected

### Requirement: Derive session attributes from verified claims
The system SHALL derive the session room id as
`application_id/room_id` — the claim's `application_id` prefixing the
claim's `room_id` — and SHALL expose `application_id`,
`participant_id`, `stream_type`, and `custom_params` as session
attributes taken from the claims. `application_id`, `room_id`,
`participant_id`, and `stream_type` are required claims; missing or
malformed required claims SHALL be rejected.

#### Scenario: room id is namespaced by application
- **WHEN** a verified token has `application_id` claim `app-1` and
  `room_id` claim `conference/audio/42`
- **THEN** the session room id is `app-1/conference/audio/42`

#### Scenario: same room claim in different apps stays isolated
- **WHEN** tokens from two different applications carry the same
  `room_id` claim
- **THEN** they resolve to different session room ids and do not share
  a PubSub topic

#### Scenario: application id is exposed as a session attribute
- **WHEN** a token authenticates with `application_id` claim `app-1`
- **THEN** the session carries `app-1` as its `application_id`
  attribute alongside the namespaced room id

#### Scenario: missing required claim rejects
- **WHEN** a verified token lacks `application_id`, `room_id`,
  `participant_id`, or `stream_type`
- **THEN** the connection is rejected

## REMOVED Requirements

### Requirement: Resolve the signing key through the kid header
**Reason**: The `kid` header no longer carries a composite
`application_id/key_id` value — it is a single opaque public key id,
and the application id moved into the verified claims.
**Migration**: Token issuers must emit `kid` as the bare key id and
add an `application_id` claim; the server applies both in the same
deployed change.
