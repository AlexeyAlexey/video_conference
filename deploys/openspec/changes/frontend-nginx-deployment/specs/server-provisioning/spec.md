# Spec Delta

## MODIFIED Requirements

### Requirement: FHS directory layout
App files SHALL live under FHS paths named after the app slot: releases under
`/opt/<app>/releases/` with an `/opt/<app>/current` symlink, env/config under
`/etc/<app>/`, and variable state (databases) under `/var/lib/<app>/`.
Frontend static content SHALL live under `/var/www/frontend/` instead of
`/opt`, with releases under `/var/www/frontend/releases/` and a
`/var/www/frontend/current` symlink.

#### Scenario: Directory tree created
- **WHEN** the provisioning playbook runs for an app slot
- **THEN** `/opt/<app>/releases`, `/etc/<app>`, and `/var/lib/<app>` exist —
  or `/var/www/frontend/releases` and `/etc/frontend` for the frontend slot

### Requirement: Scoped service restart privilege
Each app user that owns a systemd service SHALL be able to restart only its
own service via a `sudoers.d` entry granting `NOPASSWD` for `systemctl
restart <service>` (plus `start`/`stop`/status for that unit). No other sudo
rights SHALL be granted. An app slot with no service SHALL have no sudoers
entry.

#### Scenario: Restart own service
- **WHEN** the app user runs `sudo systemctl restart <own-service>`
- **THEN** the command succeeds

#### Scenario: Cannot restart other services
- **WHEN** the app user attempts `sudo systemctl restart` on a different unit
- **THEN** sudo denies the command

#### Scenario: Static app has no sudo rights
- **WHEN** provisioning runs for a slot with no service (the frontend)
- **THEN** no `/etc/sudoers.d/` entry exists for that user and `sudo -l`
  reports no allowed commands
