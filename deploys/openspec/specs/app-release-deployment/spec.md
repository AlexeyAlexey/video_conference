# App Release Deployment Specification

## Purpose

Defines how a compiled release reaches a host and becomes the running service:
timestamped releases under `/opt`, an atomic `current` symlink, and a systemd
unit that runs the app as its own user with its env file.

## Requirements

### Requirement: Timestamped release delivery
A release SHALL be delivered as a tarball to the app user's SSH account and
extracted under the slot's release root —
`/opt/<app>/releases/<timestamp>/` for service-backed slots,
`/var/www/frontend/releases/<timestamp>/` for the frontend slot — leaving
previous releases intact for rollback.

#### Scenario: Push a new release
- **WHEN** the push script runs with a release tarball and the app host
- **THEN** the release appears under `/opt/<app>/releases/<timestamp>/`
  alongside earlier releases

#### Scenario: Push a static release
- **WHEN** `push_release_frontend.sh` runs
- **THEN** the release appears under
  `/var/www/frontend/releases/<timestamp>/` alongside earlier releases

### Requirement: Atomic activation
Activating a release SHALL mean repointing the slot's `current` symlink —
`/opt/<app>/current` or `/var/www/frontend/current` — to the new release
directory; the running service's or web server's paths SHALL resolve
through `current`, never a timestamped dir directly.

#### Scenario: Switch release
- **WHEN** the switch script names a release
- **THEN** `/opt/<app>/current` points at it atomically and the previous
  release remains in place

#### Scenario: Switch a static release
- **WHEN** `switch_release_frontend.sh` names a release
- **THEN** `/var/www/frontend/current` points at it atomically and the web
  server immediately serves the new content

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

### Requirement: Releases without migrations switch cleanly
Switching a release that ships no migrate command SHALL succeed: the
switch SHALL repoint `current`, skip the migrate step, and still restart
the service. A missing `bin/migrate` SHALL NOT abort the switch or leave
the new release unactivated.

#### Scenario: Non-database release switches
- **WHEN** `switch_release.sh stream_server <host>` runs against a release
  whose `bin/` contains no `migrate` script
- **THEN** `/opt/stream_server/current` repoints atomically and
  `systemctl restart stream_server` is issued without a migrate step
  failing

#### Scenario: Database-backed releases still migrate
- **WHEN** `switch_release.sh backend <host>` runs
- **THEN** `bin/migrate` executes with the env file loaded before the
  service restarts, exactly as before

### Requirement: Restart through per-unit authorization
For service-backed apps the restart step SHALL be a plain
`systemctl restart <service>` executed by the app user and authorized by
its per-unit grant — no root SSH access and no `sudo` invocation is used
during a routine deploy. Static releases SHALL require no privileged call
at all.

#### Scenario: Deploy without root SSH or sudo
- **WHEN** the full push-and-switch flow runs
- **THEN** every remote command authenticates as the app user and the only
  privileged operation is `systemctl restart <service>` authorized by the
  per-unit grant

#### Scenario: Static deploy needs no privilege
- **WHEN** the frontend push-and-switch flow runs
- **THEN** every remote command authenticates as the `frontend` user and
  no service-management call is made

### Requirement: Static release switch
Switching a static-content release SHALL be the symlink flip alone: no env
file is sourced, no migrate command runs, and no service is restarted.
Rollback SHALL mean repointing `current` to an earlier release.

#### Scenario: Switch without service steps
- **WHEN** `switch_release_frontend.sh` runs
- **THEN** it performs only the atomic `current` repoint and exits
  successfully without sourcing an env file, running `bin/migrate`, or
  invoking `systemctl`

#### Scenario: Static rollback
- **WHEN** `switch_release_frontend.sh` names an older release
- **THEN** the site serves that release's content again
