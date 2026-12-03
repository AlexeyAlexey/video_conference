# Application Connection Info Specification

## Purpose

Lets an application resolve `{key, country_code}` pairs to the
connection info of an assigned stream server, chosen deterministically
per key, through the stream server admin portal API.

## Requirements

### Requirement: Connection info endpoint accepts application credentials only

The connection info endpoint SHALL be served at
`POST /stream-server-admin/api/application/connection-info` and accept
only `aak_` credentials. A request authenticated with an `ssak_`
credential SHALL be rejected with 401, even when the credential itself
is valid and enabled.

#### Scenario: Stream server credential rejected

- **WHEN** a request to the connection info endpoint presents a valid
  enabled `ssak_` secret
- **THEN** the request is rejected with 401

#### Scenario: Application credential accepted

- **WHEN** a request presents a valid enabled `aak_` secret
- **THEN** the request is authenticated as that credential's application

### Requirement: Disabled application rejected

Requests presenting an `aak_` credential whose owning application is
disabled SHALL be rejected with 401 during authentication, before the
endpoint runs — indistinguishable from an invalid credential.

#### Scenario: Disabled application

- **WHEN** an enabled `aak_` credential belongs to a disabled application
- **THEN** the request is rejected with 401

### Requirement: Unsatisfiable country fails the request

When no assigned stream server matches an entry's `country_code`, the
endpoint SHALL reject the whole request with 422 and an error body
naming the country codes that could not be satisfied — no partial
results are returned.

#### Scenario: No server for a country

- **WHEN** an assigned server exists for `"us"` but none for `"de"` and
  the `keys` list contains entries for both codes
- **THEN** the response is 422 and the error body names `"de"`

#### Scenario: No assigned servers at all

- **WHEN** the application has no assigned stream servers
- **THEN** the response is 422

### Requirement: Connection info response

On success the endpoint SHALL respond 200 with a JSON array carrying one
entry per requested `keys` element, in request order. Each entry SHALL
echo the request's `key` and contain the normalized (lowercase)
`country_code`, `url` formed as `"https://" <> host`, and `cert_hash`
only when the selected server has one stored.

#### Scenario: Successful resolution

- **WHEN** every requested `country_code` resolves to an assigned server
- **THEN** the response is 200 with an array whose entries carry `key`,
  `country_code`, `url`, and `cert_hash` when present

#### Scenario: Server without a certificate hash

- **WHEN** the selected server has no `cert_hash` stored
- **THEN** that entry contains `key`, `country_code`, and `url`, and no
  `cert_hash` key

### Requirement: Keys request validation

The request body SHALL be a JSON object with a `keys` list of 1 to 4
entries. Each entry SHALL carry a non-empty string `key` and a
`country_code` — either an ISO 3166-1 alpha-2 code or the wildcard
`"any"` — matched case-insensitively and normalized to lowercase.
Requests violating these rules SHALL be rejected with 400.

#### Scenario: Missing keys

- **WHEN** the body has no `keys` list, an empty one, or a value that is
  not a list
- **THEN** the response is 400

#### Scenario: Duplicate key

- **WHEN** two entries carry the same `key` value with different
  `country_code`s
- **THEN** each entry resolves against its own country's pool

#### Scenario: Missing or malformed fields

- **WHEN** an entry lacks `key` or `country_code`, `key` is empty, or
  `country_code` is neither an alpha-2 code nor `"any"`
- **THEN** the response is 400

#### Scenario: Case-insensitive country

- **WHEN** an entry's `country_code` is `"US"` or `"De"`
- **THEN** it is accepted and resolved as the normalized `"us"` / `"de"`
  code

#### Scenario: Case-insensitive wildcard

- **WHEN** an entry's `country_code` is `"ANY"` or `"Any"`
- **THEN** it is accepted and resolved as the normalized `"any"`
  wildcard

### Requirement: Same key and country converge on one server

Every request carrying the same `key` and `country_code` under the same
application SHALL resolve to the same stream server while the assigned
pool is unchanged — all participants sharing a key and country connect
to the same server. The same `key` requested with a different
`country_code` MAY resolve to a different server.

#### Scenario: Shared key and country pin participants together

- **WHEN** multiple requests carry the same `key` and `country_code`
  under the same application
- **THEN** every request resolves to the same stream server

#### Scenario: Different country resolves from its own pool

- **WHEN** the same `key` is requested with a different `country_code`
- **THEN** it resolves from that country's assigned pool — which may be
  a different server

### Requirement: Deterministic selection per key

For each entry the endpoint SHALL select one server from those assigned
to the application in that entry's requested country by hashing `key`
together with each server's identity and choosing the highest-ranked
server (rendezvous selection), ignoring `load`. Resolution is
stateless — the same `(application_id, key)` and assigned pool SHALL
always produce the same server.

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

A `country_code` of `"any"` SHALL resolve the entry against every stream
server assigned to the application — all countries plus servers with no
`country` set — using the same rendezvous selection per `key`. `"any"`
SHALL be unsatisfiable only when the application has no assigned stream
servers at all.

#### Scenario: Resolves from the whole assigned pool

- **WHEN** the application has assigned servers across multiple
  countries and an entry carries `country_code` `"any"`
- **THEN** the entry resolves to one server drawn from the entire
  assigned pool and echoes `country_code` `"any"`

#### Scenario: Servers without a country participate

- **WHEN** an assigned server has no `country` set and it is the only
  assigned server
- **THEN** an `"any"` entry resolves to that server

#### Scenario: Wildcard unsatisfiable only with no assigned servers

- **WHEN** the application has no assigned stream servers and an entry
  carries `country_code` `"any"`
- **THEN** the response is 422 and the error body names `"any"`
