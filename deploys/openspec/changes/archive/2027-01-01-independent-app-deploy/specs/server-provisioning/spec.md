# Spec Delta

## ADDED Requirements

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

## MODIFIED Requirements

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
