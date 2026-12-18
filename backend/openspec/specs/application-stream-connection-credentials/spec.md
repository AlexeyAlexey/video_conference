# Application Stream Connection Credentials Specification

## Purpose

Issues stream server connection credentials — the selected server's
`url` and `cert_hash` plus a portal-signed join JWT — per requested
`{key, country_code, stream_type}` entry to an authenticated `aak_`
application over the stream server admin portal API.

## Requirements

### Requirement: Connection credentials endpoint accepts application credentials only

The connection credentials endpoint SHALL be served at
`POST /stream-server-admin/api/application/connection-credentials` and
accept only `aak_` credentials. A request authenticated with an `ssak_`
credential SHALL be rejected with 401, even when the credential itself
is valid and enabled.

#### Scenario: Stream server credential rejected

- **WHEN** a request to the connection credentials endpoint presents a
  valid enabled `ssak_` secret
- **THEN** the request is rejected with 401

#### Scenario: Application credential accepted

- **WHEN** a request presents a valid enabled `aak_` secret
- **THEN** the request is authenticated as that credential's application

### Requirement: Disabled application rejected

Requests presenting an `aak_` credential whose owning application is
disabled SHALL be rejected with 401 during authentication, before the
endpoint runs — indistinguishable from an invalid credential.

#### Scenario: Disabled application

- **WHEN** an enabled `aak_` credential belongs to a disabled
  application
- **THEN** the request is rejected with 401

### Requirement: Credentials request validation

The request body SHALL carry an integer `participant_id` and a `keys`
list of 1 to 4 entries, each a `{"key", "country_code", "stream_type"}`
object. `key` is a non-empty string of at most 64 characters;
`country_code` is an ISO 3166-1 alpha-2 code or the `"any"` wildcard,
matched case-insensitively and normalized to lowercase; `stream_type`
is one of `"video"`, `"audio"`, `"any"`. Violations SHALL be rejected
with 400.

#### Scenario: Missing participant id

- **WHEN** the body has no `participant_id`, or a non-integer one
- **THEN** the response is 400

#### Scenario: Missing or malformed keys list

- **WHEN** the body has no `keys` list, an empty one, one over 4
  entries, or a value that is not a list
- **THEN** the response is 400

#### Scenario: Malformed entry rejected

- **WHEN** an entry lacks `key`, `country_code`, or `stream_type`, or
  `key` is empty or exceeds 64 characters, or `country_code` is
  neither an alpha-2 code nor `"any"`
- **THEN** the response is 400

#### Scenario: Unsupported stream type rejected

- **WHEN** an entry's `stream_type` is not `"video"`, `"audio"`, or
  `"any"`
- **THEN** the response is 400

#### Scenario: Case-insensitive country

- **WHEN** an entry's `country_code` is `"US"` or `"De"`
- **THEN** it is accepted and resolved as the normalized `"us"` /
  `"de"` code

#### Scenario: Same key with different stream types

- **WHEN** two entries carry the same `key` with different
  `stream_type` values
- **THEN** each entry resolves independently and receives its own
  credentials

### Requirement: Unsatisfiable country fails the request

When no assigned stream server matches an entry's `country_code`, the
endpoint SHALL reject the whole request with 422 and an error body
naming the country codes that could not be satisfied — no partial
results are returned.

#### Scenario: No server for a country

- **WHEN** an assigned server exists for `"us"` but none for `"de"`
  and the `keys` list contains entries for both codes
- **THEN** the response is 422 and the error body names `"de"`

#### Scenario: No assigned servers at all

- **WHEN** the application has no assigned stream servers
- **THEN** the response is 422

### Requirement: Same key and country converge on one server

Every request carrying the same `key` and `country_code` under the
same application SHALL resolve to the same stream server while the
assigned pool is unchanged — all participants sharing a key and
country connect to the same server. `stream_type` does not participate
in selection; the same `key` MAY resolve differently per country.

#### Scenario: Shared key and country pin participants together

- **WHEN** multiple requests carry the same `key` and `country_code`
  under the same application with different `participant_id` values
- **THEN** every request resolves to the same stream server

#### Scenario: Same key in another country uses its own pool

- **WHEN** the same `key` is requested with a different `country_code`
- **THEN** it resolves from that country's assigned pool — which may
  be a different server

### Requirement: Deterministic selection per key

For each entry the endpoint SHALL select one server from those
assigned to the application in that entry's requested country by
hashing `key` together with each server's identity and choosing the
highest-ranked server (rendezvous selection), ignoring `load`.
Resolution is stateless — the same `(application_id, key)` and
assigned pool SHALL always produce the same server.

#### Scenario: Pool change remaps only the affected keys

- **WHEN** a server leaves the assigned pool and `key`s that hashed to
  it are requested again
- **THEN** they deterministically resolve to the same replacement
  server, while keys mapped to remaining servers are unchanged

#### Scenario: Different keys can resolve differently

- **WHEN** entries carry different `key` values for the same country
  whose assigned pool has more than one server
- **THEN** different keys may resolve to different servers

### Requirement: Wildcard country resolves against the full assigned pool

A `country_code` of `"any"` SHALL resolve the entry against every
stream server assigned to the application — all countries plus servers
with no `country` set — using the same rendezvous selection per `key`.
`"any"` SHALL be unsatisfiable only when the application has no
assigned stream servers at all.

#### Scenario: Resolves from the whole assigned pool

- **WHEN** the application has assigned servers across multiple
  countries and an entry carries `country_code` `"any"`
- **THEN** the entry resolves to one server drawn from the entire
  assigned pool and echoes `country_code` `"any"`

#### Scenario: Wildcard unsatisfiable only with no assigned servers

- **WHEN** the application has no assigned stream servers and an entry
  carries `country_code` `"any"`
- **THEN** the response is 422 and the error body names `"any"`

### Requirement: Connection credentials response

On success the endpoint SHALL respond 200 with a JSON array carrying
one entry per requested `keys` element, in request order. Each entry
SHALL echo the request's `key` and `stream_type` and contain the
normalized (lowercase) `country_code`, `uri` formed as `"https://" <>
host <> "?auth_token=" <> token`, `cert_hash` only when the selected
server has one stored, and `token` — the entry's join JWT.

#### Scenario: Successful resolution

- **WHEN** every requested `country_code` resolves to an assigned
  server
- **THEN** the response is 200 with an array whose entries carry
  `key`, `country_code`, `stream_type`, `uri`, `token`, and
  `cert_hash` when present

#### Scenario: Uri carries the token

- **WHEN** an entry resolves successfully
- **THEN** its `uri` is `"https://" <> host <> "?auth_token=" <> token`
  where `token` is the same JWT returned in the entry's `token` field

#### Scenario: Server without a certificate hash

- **WHEN** the selected server has no `cert_hash` stored
- **THEN** that entry has no `cert_hash` key

### Requirement: Join token signed by a portal signing key

Every `token` SHALL be a JWT signed by the portal's first enabled,
non-deleted signing key (ordered by `inserted_at`): the JWT `kid`
header SHALL be the key's record id and `alg` the key's `algorithm`.
All tokens of one request SHALL be signed by the same key.

#### Scenario: Signed by the first enabled key

- **WHEN** several enabled signing keys exist
- **THEN** every token's `kid` is the record id of the
  earliest-inserted enabled non-deleted key

### Requirement: Join token claims

Each entry's token claims SHALL carry `participant_id` equal to the
request's integer `participant_id`, `application_id` equal to the
application's id, `room_id` equal to the entry's `key` verbatim,
`stream_type` equal to the entry's `stream_type`, `host` equal to the
selected server's `host`, and `exp` fixed in code to two hours from
issue — `exp` is not a request parameter.

#### Scenario: Claims carry join data

- **WHEN** a token is issued for key `"room-1"`, stream type `"video"`,
  participant 7
- **THEN** it carries `room_id` `"room-1"`, `stream_type` `"video"`,
  `participant_id` 7, `application_id`, `host`, and an `exp` about two
  hours out

### Requirement: Missing signing key fails credential issuance

When the portal has no enabled, non-deleted signing key or its stored
private key cannot be decrypted, the request SHALL fail with 503 and
no credentials are issued.

#### Scenario: No usable signing key

- **WHEN** every signing key is disabled or deleted
- **THEN** the endpoint rejects the request with 503

### Requirement: Room key is exposed to the stream tier

The request's `key` SHALL be embedded verbatim in each entry's JWT
`room_id` claim, where stream servers can read it. Documentation SHALL
warn that `key` must not carry sensitive information.

#### Scenario: Key appears in the token

- **WHEN** credentials are issued for an entry
- **THEN** the entry's `key` appears verbatim in the JWT `room_id`
  claim
