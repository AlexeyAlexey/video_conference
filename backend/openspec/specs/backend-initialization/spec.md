# Backend Initialization Specification

## Purpose

Automated initialization of a fresh deployment's stream-server-admin portal and
admin portal state via mix tasks, replacing the manual multi-step portal UI
procedure required before media can flow.

## Requirements

### Requirement: Portal application and API key bootstrap

The `init.stream_server_admin.application` mix task SHALL create an enabled
application and an enabled `aak_` application API key in the stream server
admin portal, and SHALL print the application UUID and the plaintext `aak_`
secret so they can be passed to subsequent tasks. The plaintext secret is shown
once at creation and never stored.

#### Scenario: Initialize a fresh application

- **WHEN** the task runs
- **THEN** an enabled application exists in the portal database, an enabled
  `aak_` API key exists for it, and the task output contains the application
  UUID and the `aak_` secret

### Requirement: Self stream service app bootstrap

The `init.admin.stream_service` mix task SHALL register an admin-portal stream
service app whose id is the portal application UUID supplied via `--app-id`,
mark it `self` and enabled, store the `--api-key` `aak_` secret (encrypted) as
its enabled API key, and generate a disabled signing key with no `key_id`. The
app host SHALL default to `http://localhost:4000` and be overridable via
`--host`; the signing algorithm SHALL default to `RS256` and be overridable via
`--algorithm`.

#### Scenario: Register the self app from task output

- **WHEN** the task runs with `--app-id` and `--api-key` produced by
  `init.stream_server_admin.application`
- **THEN** an enabled `self` stream service app exists with that UUID and host,
  one enabled API key decrypts to the same `aak_` secret, and one disabled
  signing key exists for the app

#### Scenario: Missing app id

- **WHEN** the task runs without `--app-id` or `--api-key`
- **THEN** the task fails without creating any records

### Requirement: Stream server registration and credential minting

The `init.stream_server_admin.stream_server` mix task SHALL register a stream
server in the portal (`--host` defaulting to `localhost:4443`, `--country`
defaulting to `us`, optional `--cert-hash`), assign the application given by
`--app-id` to it, and mint an enabled `ssak_` stream server API key, printing
the stream server UUID and the plaintext `ssak_` secret for the stream server's
`ssak_key` file / `STREAM_ADMIN_API_KEY` configuration.

#### Scenario: Register a local stream server

- **WHEN** the task runs with `--app-id`
- **THEN** a stream server with the given (or default) host and country exists,
  the application is assigned to it, and the output contains the server UUID
  and the `ssak_` secret

#### Scenario: Invalid country

- **WHEN** the task runs with a `--country` outside the supported ISO alpha-2
  codes
- **THEN** the task fails and no stream server is created

### Requirement: Signing key publish and enable

The `init.admin.signing_key` mix task SHALL publish the self app's unpublished
signing key to the portal's public-keys API (storing the returned `key_id` on
the key) and then enable it. When `--host` (default `http://localhost:4000`)
differs from the app's stored host, the app host SHALL be updated first. The
task SHALL fail when the remote portal API is unreachable, when the app has no
unpublished signing key, or when the signing key is already published.

#### Scenario: Publish and enable

- **WHEN** the task runs while the backend endpoint is reachable at the app host
- **THEN** a portal public-key record exists for the application carrying the
  signing key's public key and algorithm, the signing key's `key_id` equals
  that record's UUID, and both records are enabled

#### Scenario: Remote unreachable

- **WHEN** the portal API cannot be reached at the app host
- **THEN** the task fails and the signing key remains unpublished and disabled

### Requirement: Machine-readable task output

Every initialization task SHALL accept `--output-format` with values `plain`
(default) or `json`. `plain` prints labeled lines for human use; `json`
prints a single JSON object carrying the task's output values and nothing
else on stdout, so a script can consume it. Errors SHALL go to stderr with a
non-zero exit status in both formats and SHALL NOT appear in the JSON
payload.

#### Scenario: JSON output

- **WHEN** `init.stream_server_admin.application` runs with
  `--output-format json`
- **THEN** stdout is a single JSON object containing `application_id` and
  `api_key`, parseable by a script

#### Scenario: Invalid format

- **WHEN** a task runs with an `--output-format` value other than `plain` or
  `json`
- **THEN** the task fails without performing any writes
