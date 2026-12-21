# Proposal

## Why

The existing Ansible deployment puts everything under `/home/*`, runs every
service as `root`, deploys over a single shared SSH identity, and is out of
date with the apps it deploys (`http3_server` was renamed to `stream_server`,
the backend now requires env vars the env template does not render, and
`signaling_server` has no deployment path at all). We need a deployment that
follows the Filesystem Hierarchy Standard, isolates each app under its own
deploy/runtime user, and works whether the apps share one server or are spread
across several.

## What Changes

- **BREAKING** — The Ansible project moves from `ansible/videoconference/` to a
  consolidated `deploys/` directory at the monorepo root that holds playbooks,
  roles, `group_vars/`, inventory, README, and the release helper scripts
  (`gen_release.sh`, `push_release.sh`, `switch_release.sh`). The old per-app
  `deploys/` shell scripts are superseded.
- **BREAKING** — App files move off `/home/*` onto FHS paths: releases under
  `/opt/<app>/releases/` with an `/opt/<app>/current` symlink, env files under
  `/etc/<app>/`, and databases/state under `/var/lib/<app>/`. Frontend content
  lives under `/var/www/frontend/`.
- Each app gets a dedicated deploy/runtime user (`backend`, `stream_server`,
  `signaling_server`, `frontend`), created by a `provision.yml` playbook run as
  root. Each user's `authorized_keys` gets a configurable admin pubkey
  (default `~/Documents/certs/lightnode.pub`). Deploy scripts authenticate as
  the app user; a narrow `sudoers.d` rule grants only `systemctl restart
  <service>`.
- Services run as their app user (not root). `backend.service` binds `:443` via
  `AmbientCapabilities=CAP_NET_BIND_SERVICE`; units run with a writable `HOME`
  under `/var/lib/<app>` for the BEAM cookie.
- Naming aligns on one slot name per app (`backend`, `stream_server`,
  `signaling_server`, `frontend`): user, `/opt` dir, `/etc` dir, `/var/lib`
  dir, env file, systemd unit — and the OTP release — all use it. The backend
  release is renamed `backend` via `releases:` in `backend/mix.exs`; the OTP
  app stays `:video_conference` internally, while `rel/overlays/bin/*` and
  both Dockerfiles follow to `bin/backend` / `rel/backend`.
- Certs are generated once on the control node and distributed to each host,
  so apps may live on different servers with different IPs. The shared 12-day
  self-signed media cert (WebTransport pinning limit) is kept for now; the
  backend computes `HTTP3_SERVER_CERT_HASH` from it as today. Redesign of the
  cert-hash flow is deferred to the stream_server deploy change — README and
  AGENTS.md must carry this note.
- `backend.yml` renders the env file with all vars the current
  `runtime.exs` needs, including `STREAM_SERVER_ADMIN_DATABASE_PATH`,
  `SIGNALING_SERVER_ADMIN_DATABASE_PATH`, `SECRET_KEY_TO_ENCRYPT_PRIVATE_KEY`
  (new vault secret), `SIGNALING_SERVER_SOCKET_SCHEME`, and optional
  `DEFAULT_STREAM_SERVER_APP_ID` / `DEFAULT_STREAM_SERVER_API_KEY`.
- README documents the playbook run order and the recipe for adding another
  app (user list entry, role, env/unit templates, group_vars).
- Out of scope this round: `stream_server`, `signaling_server`, and `frontend`
  env/unit playbooks (provisioning scaffolds them; their roles come later),
  cert renewal automation (README documents re-running `certs.yml`), and
  `signaling_server` release tooling (it has no Dockerfile/`rel/` yet — a
  prerequisite recorded in the README).

## Capabilities

### New Capabilities

- `server-provisioning`: Per-app deploy users with key-only SSH, FHS
  directory trees with recommended ownership/permissions, and scoped sudoers
  rules — applied to any target host via a root-run playbook.
- `certificate-management`: Control-node generation of the self-signed media
  cert and JWT key material, distribution of key+cert only to hosts that need
  them, and per-host cert-hash derivation for WebTransport pinning.
- `app-release-deployment`: The release lifecycle contract — timestamped
  release tarballs pushed over the app user's SSH, extracted under
  `/opt/<app>/releases/`, activated by flipping `current`, plus the systemd
  unit and env file that run the app as its user.

### Modified Capabilities

<!-- No existing specs — this project has no capabilities under openspec/specs/ yet. -->

## Impact

- **Restructured**: `ansible/videoconference/` content (roles, group_vars,
  hosts, playbooks, ansible.cfg) migrates under `deploys/` at the monorepo
  root; `openspec/` and `.devin/` project metadata move with it.
- **Obsolete**: `backend/deploys/`, `stream_server/deploys/`,
  `frontend/deploys/` scripts (replaced by `deploys/scripts/`); the
  `videoconference`, `stream_server`, `videoconference_frontend` roles are
  replaced by `users`, `certs`, `backend` roles.
- **Remote hosts**: new users/groups/dirs; services stop running as root.
  The `videoconference` systemd unit is renamed `backend.service`.
- **Inventory**: unchanged shape (one host per app group); now exercised for
  genuinely different IPs per app.
- **Backend repo**: `mix.exs` gains a `releases:` entry naming the release
  `backend`; `rel/overlays/bin/{server,migrate}{,.bat}`, `Dockerfile`, and
  `Dockerfile.deb12` updated for `bin/backend` / `rel/backend`.
- **Secrets**: `SECRET_KEY_TO_ENCRYPT_PRIVATE_KEY` added to the vault.
