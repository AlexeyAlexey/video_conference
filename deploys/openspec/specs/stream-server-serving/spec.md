# Stream Server Serving Specification

## Purpose

Runs the WebTransport/QUIC media server as a managed systemd service on its
slot: a root-managed env file supplies its runtime contract, it terminates
TLS with the shared media certificate, and it reaches the backend's
stream-server-admin endpoint to authenticate connecting clients.

## Requirements

### Requirement: Root-managed environment contract
The stream_server slot SHALL have an env file at
`/etc/stream_server/stream_server.env` owned `root:stream_server` mode
`0640` defining at least `MIX_ENV`, `HOST`, `PORT`, `SSL_CERT_PATH`,
`SSL_KEY_PATH`, and `STREAM_ADMIN_URL`. `MIX_ENV` SHALL be set to `prod` —
the release's runtime config fails to boot without it.

#### Scenario: Env file rendered
- **WHEN** the stream_server playbook runs
- **THEN** `/etc/stream_server/stream_server.env` exists with all six
  variables and is readable by the `stream_server` user but writable only
  by root

#### Scenario: Missing MIX_ENV is not possible
- **WHEN** the env file is rendered
- **THEN** `MIX_ENV=prod` is present so the release's runtime config
  resolves `System.fetch_env!("MIX_ENV")`

### Requirement: QUIC service binding
`stream_server.service` SHALL run the release through
`/opt/stream_server/current/app` as the `stream_server` user and bind the
configured `PORT` on both UDP and TCP, terminating TLS with the media
certificate at `SSL_CERT_PATH`/`SSL_KEY_PATH`. The unit SHALL NOT run as
root and SHALL require no capability for the unprivileged port 4433.

#### Scenario: Service binds media port
- **WHEN** `stream_server.service` starts after a release is switched
- **THEN** the process runs as user `stream_server` and listens on
  UDP and TCP port 4433 using the media certificate

#### Scenario: Cert material readable
- **WHEN** the service starts
- **THEN** the `stream_server` user reads `/etc/ssl/private/server.key`
  through its `ssl-cert` group membership

### Requirement: Admin endpoint wiring
`STREAM_ADMIN_URL` SHALL resolve to the backend slot's origin so the
service can fetch signing public keys from
`/stream-server-admin/api/public/stream-server/public-key` to authenticate
client tokens. The fetch SHALL succeed over the backend's HTTPS endpoint.

#### Scenario: Public key fetch succeeds
- **WHEN** the service requests a public key by key id from
  `STREAM_ADMIN_URL`
- **THEN** the backend responds with the key and algorithm so a client
  token can be verified

#### Scenario: Different hosts
- **WHEN** the stream_server and backend slots map to different
  `ansible_host` addresses
- **THEN** `STREAM_ADMIN_URL` still resolves to the backend slot's origin

### Requirement: Managed lifecycle
`stream_server.service` SHALL be installed enabled (not started) by the
playbook, log to the journal under its own identifier, restart
automatically on failure, and apply the same sandboxing conventions as the
backend unit, with a writable `HOME` under `/var/lib/stream_server`.

#### Scenario: Enabled after provisioning
- **WHEN** the stream_server playbook completes
- **THEN** the unit is enabled and `daemon_reload`ed but left stopped until
  the first release switch starts it

#### Scenario: Crash recovery
- **WHEN** the running service exits with a failure
- **THEN** systemd restarts it automatically
