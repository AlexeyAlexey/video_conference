# Application Stream Server Keys Specification

## Purpose

Lets an application list and manage its own stream server public keys
through the stream server admin portal API, authenticated by its `aak_`
credential, so key lifecycle can be automated without the portal UI.

## Requirements

### Requirement: Key management endpoints accept application credentials only

The public key list and management endpoints SHALL accept only `aak_`
credentials. A request authenticated with an `ssak_` credential SHALL be
rejected with 401, even when the credential itself is valid and enabled.

#### Scenario: ssak credential rejected

- **WHEN** a request to any public key list or management endpoint
  presents a valid enabled `ssak_` credential
- **THEN** the system responds 401

### Requirement: Disabled application rejected

Requests presenting an `aak_` credential whose owning application is
disabled SHALL be rejected with 401 during authentication, before the
endpoint runs — indistinguishable from an invalid credential.

#### Scenario: Credential on disabled application

- **WHEN** a request presents an enabled `aak_` credential whose owning
  application is disabled
- **THEN** the system responds 401

### Requirement: Public key listing

`GET /api/application/public-keys` SHALL respond 200 with a JSON array
of the authenticated application's stream server public keys that have
not been removed. Each entry SHALL carry `key_id` (the record's id),
`name`, `description`, `algorithm`, `external_id`, and `enabled`.

#### Scenario: List returns own live keys only

- **WHEN** an authenticated application has live keys and removed keys,
  and another application also has keys
- **THEN** the response contains only the authenticated application's
  live keys, each with `key_id`, `name`, `description`, `algorithm`,
  `external_id`, and `enabled`

### Requirement: Public key fetch

`GET /api/application/public-keys/get` SHALL take a required `key_id`
param and respond 200 with `%{key_id, key, name, description,
algorithm, external_id, enabled}` for one of the authenticated
application's live keys. An unknown, removed, or foreign `key_id`
SHALL be rejected with 404 — indistinguishable from one another — and
a missing or malformed `key_id` with 400.

#### Scenario: Key record returned

- **WHEN** an authenticated application requests `get` with the
  `key_id` of one of its live keys
- **THEN** the system responds 200 with the full key entry
  (`key_id`, `key`, `name`, `description`, `algorithm`, `external_id`,
  `enabled`)

#### Scenario: Unknown key id rejected

- **WHEN** a `get` request passes a `key_id` that does not exist, was
  removed, or belongs to another application
- **THEN** the system responds 404

### Requirement: Adding a public key

`POST /api/application/public-keys/add` SHALL create a stream server
public key owned by the authenticated application. Required params:
`public_key`, `algorithm`, `enabled`, `external_id`. Optional params:
`name`, `description`. `algorithm` SHALL be one of the supported
algorithms. The response SHALL be 200 with `%{key_id: id}` where `id`
is the created record's id — the key id stream servers later use.

#### Scenario: Key created

- **WHEN** an authenticated application posts `public_key`, `algorithm`,
  `enabled`, and `external_id`
- **THEN** the system responds 200 with `%{key_id: id}` and a new
  enabled-or-disabled key is persisted for that application

### Requirement: Add is idempotent by external_id

When an `add` request carries an `external_id` matching a live key of
the same application, the endpoint SHALL return `%{key_id: id}` of the
existing key instead of creating a duplicate, and SHALL NOT change the
stored record. After the matching key is removed, the same
`external_id` SHALL create a new key.

#### Scenario: Duplicate external_id returns existing key

- **WHEN** an application posts `add` with an `external_id` already held
  by one of its live keys
- **THEN** the system responds 200 with the existing key's `key_id` and
  no new key is created

### Requirement: Application-scoped key access

Every endpoint taking `key_id` SHALL resolve it among the authenticated
application's own live keys only. A `key_id` that is missing, removed,
or owned by another application SHALL be rejected with 404 —
indistinguishable from one another.

#### Scenario: Foreign key id rejected

- **WHEN** a request passes the `key_id` of a key owned by a different
  application
- **THEN** the system responds 404

### Requirement: Enable, disable, and remove mutations

`POST /api/application/public-keys/enable`, `/disable`, and `/remove`
SHALL each take a required `key_id` and respond 200 with `%{key_id:
id}`. Enable and disable set `enabled` and SHALL be idempotent —
redundant calls still perform the mutation and respond 200. Remove
soft-deletes the key; removing an already-removed key SHALL be 404.

#### Scenario: Idempotent enable and disable

- **WHEN** an application enables an already-enabled key, or disables
  an already-disabled key
- **THEN** the system responds 200 with `%{key_id: id}`

#### Scenario: Removed key is unreachable

- **WHEN** a key has been removed and a later request passes its
  `key_id` to any mutation endpoint
- **THEN** the system responds 404

### Requirement: Rename and description edits

`POST /api/application/public-keys/rename` SHALL take required
`key_id` and `name`; `/change-description` SHALL take required `key_id`
and `description`. Each SHALL respond 200 with `%{key_id: id}`. An
empty value SHALL be accepted and SHALL clear the field to null. No
endpoint SHALL change a key's `public_key`, `algorithm`,
`external_id`, or owning application.

#### Scenario: Empty description clears the field

- **WHEN** a request passes an existing `key_id` with an empty
  `description`
- **THEN** the system responds 200 and the key's description is null

### Requirement: Parameter validation

Requests missing a required param, or carrying a malformed `key_id` or
`external_id` UUID, a non-boolean `enabled`, or an unsupported
`algorithm`, SHALL be rejected with 400 and an `%{errors: %{detail:
...}}` JSON body.

#### Scenario: Missing required param

- **WHEN** an `add` request omits `external_id`
- **THEN** the system responds 400

### Requirement: API mutations append domain events

Enable, disable, and remove performed through the API SHALL append the
same `StreamServerPublicKeyWasEnabled`, `StreamServerPublicKeyWasDisabled`,
and `StreamServerPublicKeyWasRemoved` events as the portal mutations,
in the same transaction as the record change. Add SHALL append
`StreamServerPublicKeyWasAdded` only when it actually inserts a key —
an idempotent hit SHALL append no event.

#### Scenario: Enable through API appends its event

- **WHEN** an application enables one of its disabled keys through the
  API
- **THEN** a `StreamServerPublicKeyWasEnabled` event is appended to the
  key's stream carrying the incremented `lock_version`
