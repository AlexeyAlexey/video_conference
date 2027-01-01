# Server Provisioning Specification

## Purpose

Gives every deployable app its own isolated Unix identity — a dedicated user,
an FHS-compliant directory tree, and only the privileges it needs — provisioned
by a root-run playbook on any target host.

## Requirements

### Requirement: Per-app deploy user
Each app slot (`backend`, `stream_server`, `signaling_server`, `frontend`)
SHALL have a dedicated non-root system user of the same name on each host
assigned to the slot. A host assigned multiple slots SHALL hold one app
user per slot — never a shared or merged user. The user SHALL authenticate
by SSH key only; no password login.

#### Scenario: User created with deploy key
- **WHEN** the provisioning playbook runs against a host with an app slot
  assigned and `admin_ssh_pubkey_path` points at a readable public key file
- **THEN** the app user exists and its `~/.ssh/authorized_keys` contains that
  public key

#### Scenario: No interactive login
- **WHEN** the app user is created
- **THEN** it has no password set and key-based SSH as `<app>@<host>` succeeds
  for remote command execution and file transfer

#### Scenario: Co-located slots get distinct users
- **WHEN** one host is assigned both the `backend` and `stream_server`
  slots and both slots' provisioning has run
- **THEN** the host holds two separate users, `backend` and
  `stream_server`, each with its own home directory and authorized keys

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

### Requirement: Scoped service management privilege
Each app user that owns a systemd service SHALL be authorized — through a
polkit rule, not sudo — to run `systemctl` `start`, `stop`, `restart`,
`try-restart`, `reload`, `reload-or-restart`, `try-reload-or-restart`, and
`reset-failed` on its own unit only. No other administrative action SHALL be
granted. A slot with no service SHALL get no rule.

#### Scenario: Manage own service without sudo
- **WHEN** the app user runs `systemctl restart <own-service>` (or any
  whitelisted verb) over SSH with no agent and no sudo
- **THEN** the command succeeds

#### Scenario: Extra flags cannot break authorization
- **WHEN** the app user runs `systemctl restart <own-service> --no-pager`
  or with any other systemctl flags
- **THEN** the command is still authorized, because the grant matches the
  unit and verb, not the command line

#### Scenario: Cannot manage other services
- **WHEN** the app user attempts `systemctl restart` on a different unit
- **THEN** the operation is denied

#### Scenario: Cannot escalate beyond the unit
- **WHEN** the app user attempts `systemctl daemon-reload`,
  `systemctl enable`, or `systemctl mask` on any unit
- **THEN** the operation is denied

#### Scenario: Static app has no service privilege
- **WHEN** provisioning runs for a slot with no service (the frontend)
- **THEN** no polkit rule exists for that user and it cannot manage any
  unit

### Requirement: Multi-host support
Provisioning SHALL be idempotent and independent per host and per slot:
the same playbooks run as root SHALL provision each target host regardless
of whether apps share one server or use different servers, and regardless
of how many hosts a slot group contains.

#### Scenario: Two hosts, two apps
- **WHEN** `backend` and `stream_server` map to different `ansible_host` IPs
  and the playbook runs
- **THEN** each host gains only its own app's user and directories

#### Scenario: Two slots, one host
- **WHEN** `backend` and `stream_server` map to the same `ansible_host` and
  both slots' provisioning runs
- **THEN** the host gains both app users and both directory trees, each
  slot's config remaining independent of the other

#### Scenario: Two hosts, one slot
- **WHEN** the `stream_server` group contains two hosts and the slot's
  playbook runs
- **THEN** both hosts gain the `stream_server` user and directory tree,
  each independent of the other

### Requirement: Per-slot provisioning entry point
User and directory provisioning SHALL be invocable per app slot: a single
slot's provisioning SHALL create that slot's user and directories on the
hosts assigned to the slot, and SHALL NOT create users or directories for
slots not assigned to those hosts.

#### Scenario: Provision one slot only
- **WHEN** provisioning runs for the `backend` slot
- **THEN** the `backend` user and its directory tree exist on every host
  in the `backend` group, and no `stream_server`, `signaling_server`,
  `frontend`, or `ca_local` user is created by that run

#### Scenario: Aggregate provisioning still available
- **WHEN** the aggregate provisioning playbook runs
- **THEN** every slot's users and directories are provisioned on their
  respective hosts, with one user per assigned slot per host

### Requirement: Self-contained app deployment
Each app's playbook SHALL provision the app user and directory tree for
its own slot before configuring the app, so running one app's playbook on
a fresh host is sufficient to deploy that app end to end.

#### Scenario: Single playbook deploys an app
- **WHEN** `backend.yml` runs against a fresh host in the `backend` group
- **THEN** the `backend` user, FHS directory tree, env file, and
  `backend.service` are all in place without a separate provisioning run

#### Scenario: Deploy does not create other slots' users
- **WHEN** `backend.yml` runs against a host that also serves the
  `stream_server` slot
- **THEN** only the `backend` user is created; the `stream_server` user
  appears only when stream provisioning runs

### Requirement: Per-slot root SSH key
Each slot's hosts SHALL be reachable by Ansible as root via a configurable
SSH private key, defaulting to a shared key; a slot MAY override it with a
slot-specific key, and hosts carrying multiple slots use the machine's
single root key.

#### Scenario: Default shared key
- **WHEN** no slot- or host-specific key is configured
- **THEN** Ansible connects to every managed host as root using the shared
  default private key

#### Scenario: Slot overrides root key
- **WHEN** a slot is assigned its own root SSH key
- **THEN** Ansible connects to that slot's dedicated hosts using the
  slot's key while other slots keep the shared default
