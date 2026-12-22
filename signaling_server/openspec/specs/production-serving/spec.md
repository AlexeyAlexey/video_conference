# production-serving Specification

## Purpose

Serves the signaling server as a production OTP release: TLS-terminated on
the configured port with the shared media certificate, strict about its
required environment contract, self-migrating its SQLite database on boot,
and packaged by `Dockerfile.deb12` for the deploy pipeline.

## Requirements

### Requirement: TLS endpoint serving
In prod the endpoint SHALL serve HTTPS/WSS only — the plain HTTP listener
is not started — binding the configured `PORT` with the certificate and
private key at `SSL_CERT_PATH`/`SSL_KEY_PATH`.

#### Scenario: Secure websocket connect succeeds
- **WHEN** a client opens a secure websocket to
  `wss://<host>:<PORT>/socket/websocket` and trusts the media certificate
- **THEN** the upgrade succeeds and the socket connects

#### Scenario: Plain HTTP is not served
- **WHEN** a client attempts `http://<host>:<PORT>/`
- **THEN** the connection fails — no unencrypted listener exists on that
  port

### Requirement: TLS material required at boot
The prod runtime SHALL require `SSL_CERT_PATH` and `SSL_KEY_PATH` to be
set and non-empty; a missing or empty value SHALL prevent startup.

#### Scenario: Missing key path prevents startup
- **WHEN** `SSL_KEY_PATH` is unset or empty at boot
- **THEN** the application fails to start

#### Scenario: Missing cert path prevents startup
- **WHEN** `SSL_CERT_PATH` is unset or empty at boot
- **THEN** the application fails to start

### Requirement: Cross-origin websocket clients
The `/socket` websocket transport SHALL accept handshakes whose `Origin`
differs from the endpoint's own host and port — the browser's origin is
the frontend server, not this service.

#### Scenario: Frontend origin is accepted
- **WHEN** a browser page served by the frontend origin opens
  `wss://<host>:<PORT>/socket/websocket`
- **THEN** the handshake is not rejected for origin reasons

### Requirement: Production environment contract
In prod the runtime SHALL require `DATABASE_PATH` and `SECRET_KEY_BASE`,
and SHALL start the endpoint listener only when `PHX_SERVER` is set.
`PHX_HOST`, `PORT`, `POOL_SIZE`, and `DNS_CLUSTER_QUERY` MAY be absent and
take defaults.

#### Scenario: Missing database path prevents startup
- **WHEN** `DATABASE_PATH` is unset at boot
- **THEN** the application fails to start

#### Scenario: Missing secret key base prevents startup
- **WHEN** `SECRET_KEY_BASE` is unset at boot
- **THEN** the application fails to start

#### Scenario: Endpoint not started without PHX_SERVER
- **WHEN** the release boots without `PHX_SERVER` set
- **THEN** the endpoint listener does not serve connections

### Requirement: Release packaging
`Dockerfile.deb12` SHALL build the app into a self-contained OTP release
runnable via `bin/signaling_server start` on a Debian 12 runtime, with no
build-time tooling present in the final image.

#### Scenario: Release artifact boots
- **WHEN** the image produced by `Dockerfile.deb12` is started with the
  required env vars
- **THEN** `bin/signaling_server start` runs the application

### Requirement: Migrations applied on boot
The release SHALL apply pending SQLite migrations to the database at
`DATABASE_PATH` automatically during startup.

#### Scenario: Fresh database is migrated
- **WHEN** the release starts against a `DATABASE_PATH` file with
  unapplied migrations
- **THEN** migrations run before the endpoint accepts connections
