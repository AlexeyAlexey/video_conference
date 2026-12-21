# App Release Deployment Specification

## Purpose

Defines how a compiled release reaches a host and becomes the running service:
timestamped releases under `/opt`, an atomic `current` symlink, and a systemd
unit that runs the app as its own user with its env file.

## Requirements

### Requirement: Timestamped release delivery
A release SHALL be delivered as a tarball to the app user's SSH account and
extracted under `/opt/<app>/releases/<timestamp>/`, leaving previous releases
intact for rollback.

#### Scenario: Push a new release
- **WHEN** the push script runs with a release tarball and the app host
- **THEN** the release appears under `/opt/<app>/releases/<timestamp>/`
  alongside earlier releases

### Requirement: Atomic activation
Activating a release SHALL mean repointing `/opt/<app>/current` to the new
release directory; the running service's paths SHALL resolve through
`current`, never a timestamped dir directly.

#### Scenario: Switch release
- **WHEN** the switch script names a release
- **THEN** `/opt/<app>/current` points at it atomically and the previous
  release remains in place

### Requirement: Service runs as app user
The systemd unit SHALL set `User=<app>` and `EnvironmentFile=/etc/<app>/<app>.env`,
with a writable `HOME` (under `/var/lib/<app>`) so the runtime can create its
cookie and state.

#### Scenario: Service identity
- **WHEN** `backend.service` starts
- **THEN** the process runs as user `backend`, reads
  `/etc/backend/backend.env`, and can write under `/var/lib/backend/`

### Requirement: Privileged port without root
A service that binds a port below 1024 SHALL obtain it via
`AmbientCapabilities=CAP_NET_BIND_SERVICE` in its unit, not by running as
root.

#### Scenario: Backend binds 443
- **WHEN** `backend.service` starts as user `backend`
- **THEN** it successfully binds TCP/UDP port 443

### Requirement: Migrations before restart
Switching a database-backed release SHALL run the release's migrate command
(`bin/migrate` or equivalent) with the env file loaded before restarting the
service.

#### Scenario: Deploy with pending migrations
- **WHEN** the switch script runs for the backend
- **THEN** migrations execute against `DATABASE_PATH` under `/var/lib/backend/`
  before `systemctl restart backend` is issued

### Requirement: Restart through scoped sudo
The restart step SHALL be executed by the app user via its scoped sudoers
rule — no root SSH access is used during a routine deploy.

#### Scenario: Deploy without root SSH
- **WHEN** the full push-and-switch flow runs
- **THEN** every remote command authenticates as the app user and the only
  privileged call is `sudo systemctl restart <service>`
