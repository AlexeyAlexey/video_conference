# Shared Links Specification

## Purpose

Phones generate shared conference links — named, optionally
password-protected URLs that any participant can use to join a video
conference. Each link carries a public `link_id` that identifies it in
share URLs, credential resolution, and downstream stream and signaling
routing.

## Requirements

### Requirement: Shared link id format

A shared link's `link_id` SHALL be a non-empty string of at most 22
characters. Generated link ids SHALL be exactly 22 URL-safe characters
drawn from the `A-Za-z0-9_-` alphabet, produced with cryptographically
secure randomness.

#### Scenario: Generated link carries a nanoid

- **WHEN** a phone generates a shared link
- **THEN** the link's `link_id` is a 22-character string matching
  `^[A-Za-z0-9_-]{22}$`

#### Scenario: Oversized link id rejected

- **WHEN** a shared link is saved with a `link_id` longer than 22
  characters
- **THEN** the change is rejected and no link is persisted

#### Scenario: Empty link id rejected

- **WHEN** a shared link is saved with a missing or empty `link_id`
- **THEN** the change is rejected and no link is persisted

### Requirement: Shared link ids are globally unique

A `link_id` SHALL be unique across all shared links, regardless of the
owning phone — uniqueness is enforced by a database constraint, not
only by randomness. Every generated link SHALL carry a distinct
`link_id`; generation retries rather than surfacing a uniqueness
failure to the caller.

#### Scenario: Duplicate link id rejected across phones

- **WHEN** a shared link is saved with a `link_id` already assigned to
  a different phone's link
- **THEN** the save is rejected as a uniqueness violation

#### Scenario: Each generation mints a distinct id

- **WHEN** a phone generates two shared links
- **THEN** the two `link_id` values differ

### Requirement: Shared link resolvable by link id

The system SHALL resolve a shared link by its `link_id` alone, without
requiring the owning phone. The lookup value's format is unrestricted:
any value matching no stored `link_id` resolves as not found.

#### Scenario: Known link id resolves

- **WHEN** a request carries an existing `link_id`
- **THEN** the matching shared link is returned

#### Scenario: Unknown link id resolves as not found

- **WHEN** a request carries a `link_id` that no stored link has —
  including a malformed or over-length value
- **THEN** the lookup resolves as not found
