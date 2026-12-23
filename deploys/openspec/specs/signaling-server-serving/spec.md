# Signaling Server Serving Specification

## Purpose

Runs the WebSocket signaling server as a managed systemd service on its
slot: a root-managed env file supplies its runtime contract, it terminates
TLS with the shared media certificate, auto-migrates its SQLite database,
and it reaches the backend's signaling-server-admin endpoint to fetch the
public keys that authorize client joins.

## Requirements

### Requirement: Root-managed environment contract
The signaling_server slot SHALL have an env file at
`/etc/signaling_server/signaling_server.env` owned `root:signaling_server`
mode `0640` defining `PHX_SERVER`, `PHX_HOST`, `PORT`, `DATABASE_PATH`,
`SECRET_KEY_BASE`, `SIGNALING_ADMIN_URL`, `SIGNALING_SERVER_HOST`,
`SSL_KEY_PATH`, and `SSL_CERT_PATH`.

#### Scenario: Env file rendered
- **WHEN** the signaling_server playbook runs
- **THEN** `/etc/signaling_server/signaling_server.env` exists with all
  nine variables and is readable by the `signaling_server` user but
  writable only by root

#### Scenario: Required vars present
- **WHEN** the env file is rendered
- **THEN** `PHX_SERVER=true` is present so the release starts its endpoint,
  and the prod-only vars the release fails to boot without
  (`DATABASE_PATH`, `SECRET_KEY_BASE`, `SSL_KEY_PATH`, `SSL_CERT_PATH`)
  all have values

### Requirement: HTTPS service binding
`signaling_server.service` SHALL run the release through
`/opt/signaling_server/current/app` as the `signaling_server` user and bind
the configured `PORT` over TCP, terminating TLS with the media certificate
at `SSL_CERT_PATH`/`SSL_KEY_PATH`. The unit SHALL NOT run as root and SHALL
require no capability for the unprivileged port 4001.

#### Scenario: Service binds TLS port
- **WHEN** `signaling_server.service` starts after a release is switched
- **THEN** the process runs as user `signaling_server` and serves HTTPS on
  the configured port using the media certificate

#### Scenario: Cert material readable
- **WHEN** the service starts
- **THEN** the `signaling_server` user reads `/etc/ssl/private/server.key`
  through its `ssl-cert` group membership

### Requirement: SQLite state directory
`DATABASE_PATH` SHALL resolve to a location under
`/var/lib/signaling_server/` writable by the `signaling_server` user, so
the service's automatic migrations and WAL files succeed on boot.

#### Scenario: Database created on boot
- **WHEN** a freshly deployed service starts with no existing database
- **THEN** the release migrates and creates its SQLite database under
  `/var/lib/signaling_server/` without manual intervention

### Requirement: Admin endpoint wiring
`SIGNALING_ADMIN_URL` SHALL resolve to the backend slot's origin so the
service can fetch join-token public keys by key id from the backend's
unauthenticated public endpoint.

#### Scenario: Public key fetch succeeds
- **WHEN** the service requests a public key by key id from
  `SIGNALING_ADMIN_URL`
- **THEN** the backend responds with the key so a client join token can be
  verified

#### Scenario: Different hosts
- **WHEN** the signaling_server and backend slots map to different
  `ansible_host` values
- **THEN** `SIGNALING_ADMIN_URL` still resolves to the backend slot's
  `host`

### Requirement: Registered host consistency
`SIGNALING_SERVER_HOST` SHALL equal `<host>:<host_port>` from inventory so
it matches, byte-for-byte including the port, the `host` value of this
server's record in the backend's signaling-server-admin portal — join
tokens' `host` claim is checked against it.

#### Scenario: Token host claim verified
- **WHEN** the backend issues a join token for this signaling server
- **THEN** the token's `host` claim equals the env file's
  `SIGNALING_SERVER_HOST` value
