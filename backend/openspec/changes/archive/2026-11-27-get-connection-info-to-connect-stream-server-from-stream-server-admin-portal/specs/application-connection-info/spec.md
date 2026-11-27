# Spec Delta

## REMOVED Requirements

### Requirement: Country codes parameter validation

**Reason**: The endpoint accepts a `keys` list of `{key, country_code}`
pairs in a POST JSON body instead of `country_codes` query params on a
GET.

**Migration**: Callers switch to `POST` with a `keys` array; the former
repeated `country_codes` query param maps to one entry per code with a
caller-chosen `key`.

### Requirement: Least-loaded server selection by country

**Reason**: Selection is deterministic per `key` so callers can pin
sessions; `load` no longer participates in resolution.

**Migration**: Callers that need load-aware placement pick a fresh `key`
per request; pinned callers reuse a stable `key`.

## MODIFIED Requirements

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

## ADDED Requirements

### Requirement: Keys request validation

The request body SHALL be a JSON object with a `keys` list of 1 to 4
entries. Each entry SHALL carry a non-empty string `key` and a
`country_code` ISO 3166-1 alpha-2 code matched case-insensitively and
normalized to the stored lowercase `country` format. Requests
violating these rules SHALL be rejected with 400.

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
  `country_code` is not an alpha-2 code
- **THEN** the response is 400

#### Scenario: Case-insensitive country

- **WHEN** an entry's `country_code` is `"US"` or `"De"`
- **THEN** it is accepted and resolved as the normalized `"us"` / `"de"`
  code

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
