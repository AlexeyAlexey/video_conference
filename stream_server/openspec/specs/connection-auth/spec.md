# connection-auth Specification

## Purpose

Verifies incoming connection JWTs by resolving the `kid` header to an
application public key fetched from the stream server admin portal,
then derives the session's room, participant, and stream attributes
from the validated claims.

## Requirements

### Requirement: Resolve the signing key through the kid header
The system SHALL extract the `kid` value from the JWT protected header
and split it on `/` into an application id and a public key id,
without validating their format. A token without a `kid`, or whose
`kid` does not split into exactly two parts, SHALL be rejected.

#### Scenario: kid selects the verification key
- **WHEN** a connection presents a JWT whose header `kid` is
  `application_id/key_id`
- **THEN** the system uses `application_id` as the application id and
  `key_id` as the public key id for key resolution

#### Scenario: token without kid is rejected
- **WHEN** a connection presents a JWT with no `kid` header
- **THEN** the connection is rejected without contacting the admin
  portal

#### Scenario: kid that does not split into two parts is rejected
- **WHEN** a connection presents a JWT whose `kid` does not contain a
  `/` separator producing exactly two parts
- **THEN** the connection is rejected without contacting the admin
  portal

### Requirement: Fetch public keys from the stream server admin portal
The system SHALL request the public key from the admin portal's
stream-server public-key endpoint, passing the application id and
public key id as query parameters and the configured stream server API
key in the `X-API-Key` header. The response's `key` and `algorithm`
fields SHALL be used for signature verification.

#### Scenario: successful fetch returns key material
- **WHEN** the portal responds 200 with a `key` and `algorithm` for
  the requested `application_id`/`public_key_id`
- **THEN** the system uses that key material and algorithm to verify
  the token

#### Scenario: portal error rejects the connection
- **WHEN** the portal responds with a non-200 status or is
  unreachable
- **THEN** the connection is rejected

### Requirement: Verify the signature with the fetched key
The system SHALL verify the JWT signature using the fetched public key
and the algorithm the portal declares for it, not a hardcoded
algorithm.

#### Scenario: valid signature authenticates
- **WHEN** a JWT is signed by the private half of the key returned for
  its `kid`, using that key's declared algorithm
- **THEN** the connection is authenticated

#### Scenario: invalid signature rejects
- **WHEN** the JWT signature does not verify against the fetched key
  and algorithm
- **THEN** the connection is rejected as unauthenticated

#### Scenario: non-RS256 key verifies
- **WHEN** the portal returns an `ES256` or `EdDSA` key and the token
  is signed accordingly
- **THEN** the connection is authenticated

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

### Requirement: Derive session attributes from verified claims
The system SHALL derive the session room id as
`application_id/room_id` — the `kid`'s application id prefixing the
claim's `room_id` — and SHALL take `participant_id`, `stream_type`,
and `custom_params` from the claims. Missing or malformed required
claims SHALL be rejected.

#### Scenario: room id is namespaced by application
- **WHEN** a verified token has `kid` application id `app-1` and
  claims `room_id` `conference/audio/42`
- **THEN** the session room id is `app-1/conference/audio/42`

#### Scenario: same room claim in different apps stays isolated
- **WHEN** tokens from two different applications carry the same
  `room_id` claim
- **THEN** they resolve to different session room ids and do not share
  a PubSub topic

#### Scenario: missing required claim rejects
- **WHEN** a verified token lacks `room_id`, `participant_id`, or
  `stream_type`
- **THEN** the connection is rejected

### Requirement: No fallback to pre-kid credentials
The system SHALL reject tokens that carry only the legacy `host`
claim, and SHALL NOT fall back to environment-variable public keys.

#### Scenario: legacy host-claim token is rejected
- **WHEN** a connection presents a token with a `host` claim and no
  `kid` header
- **THEN** the connection is rejected

### Requirement: Source the stream server API key from a reload-free location
The system SHALL resolve the secret sent in the `X-API-Key` header from
`STREAM_ADMIN_API_KEY_FILE` — a file whose trimmed content is re-read on
a short refresh interval — when that variable is set, and from the
`STREAM_ADMIN_API_KEY` environment variable otherwise. A periodic
re-read that fails or yields empty content SHALL keep the previous key,
and a source that is missing, unreadable, or empty at boot SHALL prevent
startup.

#### Scenario: key read from file at boot
- **WHEN** `STREAM_ADMIN_API_KEY_FILE` points to a readable file
- **THEN** the file's trimmed content is sent as the `X-API-Key` secret

#### Scenario: rotated key is picked up without restart
- **WHEN** the file's content changes while the server is running
- **THEN** portal requests use the new key within the refresh interval

#### Scenario: unreadable or empty file keeps the previous key
- **WHEN** a periodic re-read of the file fails or yields only
  whitespace
- **THEN** the previous key remains in use and a warning is logged

#### Scenario: missing or empty file at boot prevents startup
- **WHEN** the configured file does not exist or is empty at startup
- **THEN** the application fails to boot

#### Scenario: file source takes precedence over the env var
- **WHEN** both `STREAM_ADMIN_API_KEY_FILE` and
  `STREAM_ADMIN_API_KEY` are set
- **THEN** the file is the source

#### Scenario: env var is the fallback source
- **WHEN** `STREAM_ADMIN_API_KEY_FILE` is unset
- **THEN** `STREAM_ADMIN_API_KEY` provides the secret
