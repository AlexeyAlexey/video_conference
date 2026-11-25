# Spec Delta

## ADDED Requirements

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
