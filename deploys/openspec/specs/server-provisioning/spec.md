# Server Provisioning Specification

## Purpose

Gives every deployable app its own isolated Unix identity — a dedicated user,
an FHS-compliant directory tree, and only the privileges it needs — provisioned
by a root-run playbook on any target host.

## Requirements

### Requirement: Per-app deploy user
Each app slot (`backend`, `stream_server`, `signaling_server`, `frontend`)
SHALL have a dedicated non-root system user of the same name on its target
host. The user SHALL authenticate by SSH key only; no password login.

#### Scenario: User created with deploy key
- **WHEN** the provisioning playbook runs against a host with an app slot
  assigned and `admin_ssh_pubkey_path` points at a readable public key file
- **THEN** the app user exists and its `~/.ssh/authorized_keys` contains that
  public key

#### Scenario: No interactive login
- **WHEN** the app user is created
- **THEN** it has no password set and key-based SSH as `<app>@<host>` succeeds
  for remote command execution and file transfer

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

### Requirement: Recommended ownership and permissions
Directories SHALL be owned so only the right parties can read or write:
`/opt/<app>` and `/var/lib/<app>` owned `<app>:<app>` mode `0750`;
`/etc/<app>` owned `root:<app>` mode `0750`; env files owned `root:<app>`
mode `0640` so the service reads but only root modifies secrets.

#### Scenario: Env file is root-managed
- **WHEN** an env file is rendered under `/etc/<app>/`
- **THEN** it is owned `root:<app>` with mode `0640`, readable by the service
  user but writable only by root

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

### Requirement: Multi-host support
Provisioning SHALL be idempotent and independent per host: the same playbook
run as root SHALL provision each target host regardless of whether apps share
one server or use different servers with different IPs.

#### Scenario: Two hosts, two apps
- **WHEN** `backend` and `stream_server` map to different `ansible_host` IPs
  and the playbook runs
- **THEN** each host gains only its own app's user and directories
