# Spec Delta

## MODIFIED Requirements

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

## ADDED Requirements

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
