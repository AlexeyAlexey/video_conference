# Design

## Context

See proposal.md — Why. The app-side contract is fixed by the
signaling_server repo's `release-deployability` change: an OTP release
that terminates TLS in-app on `PORT` (no HTTP listener, no reverse proxy),
reads `SSL_KEY_PATH`/`SSL_CERT_PATH`, requires `DATABASE_PATH`,
`SECRET_KEY_BASE`, `SIGNALING_ADMIN_URL`, `SIGNALING_SERVER_HOST`, and
`PHX_SERVER`, and auto-migrates its SQLite DB on release boot (no
`bin/migrate`). Deploy-side, the slot already exists: `provision/hosts`
has the `signaling_server` group, `group_vars/signaling_server.yml` sets
`app_name`/`app_service`, and `provision.yml` already creates the user,
dirs, and sudoers rule for it.

## Goals / Non-Goals

**Goals:**
- A `signaling_server` role + playbook that render the full env contract
  and install/enable the systemd unit, mirroring the established
  backend/stream_server pattern.
- Media cert/key delivery to the signaling host via the existing certs
  role.
- Docs covering the deploy order, the one-time admin-portal registration,
  and the renewed renewal procedure.

**Non-Goals:**
- No changes to `scripts/` — the release lifecycle scripts are
  app-name-generic and already handle a release without `bin/migrate`.
- No changes to `provision.yml` / `roles/users` — the slot is already
  provisioned; `app_extra_groups` flows through the existing role.
- No nginx frontend changes — the design decision in the app repo puts no
  reverse proxy in front of this service; browsers connect to
  `wss://<host>:4001` directly.
- No cert_hash-style refresh script — the signaling-server admin record
  has no `cert_hash` field (wss has no `serverCertificateHashes`
  pinning).
- No firewall management — consistent with the rest of the project.

## Decisions

### `host_port=4001` in inventory drives the whole port surface

`PORT` and `SIGNALING_SERVER_HOST` both render from `host_port`, matching
the app repo's `.env.example` contract (`PORT=4001`,
`SIGNALING_SERVER_HOST=localhost:4001`). One inventory var keeps the env
file, the admin-portal registration instructions, and any future
firewall note consistent. 4001 is unprivileged, so the unit gets
`NoNewPrivileges=yes` and no `AmbientCapabilities` — the stream_server
unit shape, not backend's.

### `group_vars/signaling_server.yml` becomes `signaling_server/{vars,vault}`

The slot needs a vaulted `secret_key_base`, and the backend convention is
a directory pair. The flat file's contents move verbatim into `vars` and
gain the TLS/database/secret vars. The vault file holds only
`vault_secret_key_base`, generated via `mix phx.gen.secret` and encrypted
with `ansible-vault encrypt` (same `ANSIBLE_VAULT_PASSWORD_FILE` as the
backend vault). Group-scoped vars mean the `vault_secret_key_base` name
does not collide with backend's.

### Cert delivery by extending `media_cert_hosts`, not a new mechanism

`roles/certs/defaults/main.yml` gains `signaling_server` in
`media_cert_hosts` and `certs.yml` gains it in the play's `hosts:` line.
The CSR needs no change — SANs are already built from every `host` in
`groups['all']`, which includes this slot. The app user reads the key via
`app_extra_groups: [ssl-cert]`, the same mechanism backend/stream_server
use.

### Env template covers exactly the app's contract — no `MIX_ENV`

The template emits the nine required vars. Unlike stream_server (whose
`runtime.exs` calls `System.fetch_env!("MIX_ENV")`), this app's runtime
config does not fetch `MIX_ENV`, so it is omitted rather than carried
along cargo-culted. `SIGNALING_ADMIN_URL` renders from
`"https://{{ hostvars[groups['backend'][0]]['host'] }}"` — the same
single-backend assumption `stream_admin_url` makes; backend listens on
443 so no port suffix is needed.

### `sqlite3` installed by the role

Copied from `roles/backend` — ops access to the SQLite DB under
`/var/lib/signaling_server` (inspect tables, check migrations) without
needing root-level tooling installed ad hoc.

### Playbook slot ordering: between `stream_server.yml` and `frontend.yml`

Keeps the service playbooks grouped and follows the conventional (not
enforced) run order: `provision.yml → certs.yml → backend.yml →
stream_server.yml → signaling_server.yml → frontend.yml`. The role
enables + `daemon_reload`s but does not start the service — the first
`switch_release.sh` brings it up, per project convention.

### Registration stays manual, documented like stream_server's

The backend's signaling-server admin portal stores `host` (unique) per
server; the deploy documents creating the record with
`host` = `<ip>:4001` and assigning it to an application. Unlike
stream_server there is no `cert_hash` to seed — nothing to script.
Alternative considered: a `bin/backend eval` registration script —
rejected, the record carries fields (name, country, description) that are
operator choices, and it is a one-time step.

## Risks / Trade-offs

- `SIGNALING_SERVER_HOST` byte-for-byte coupling: the env value must equal
  the admin record exactly — including `:4001`. Rendering it from
  `host`+`host_port` makes the correct value derivable, and the README
  states the record must match. → Mitigation: doc + single source.
- Self-signed cert on `wss://<host>:4001`: browsers scope cert exceptions
  per host:port, so users must accept the cert on `:4001` separately from
  the frontend's `:8443`. Accepted app-side (no proxy in front by design)
  → Mitigation: documented caveat in README.
- 12-day cert rotation: the endpoint reads key/cert at boot, so rotation
  now requires restarting `signaling_server` too, or it keeps serving the
  old cert until restart. → Mitigation: renewal procedure updated in
  README + spec delta.
- Flat→directory `group_vars` conversion: anything that referenced the old
  file path must be re-checked — only Ansible reads it, and a directory of
  the same name is the documented equivalent. Low risk.

## Migration Plan

1. Land the role/playbook/vars/certs changes.
2. Generate and vault-encrypt `vault_secret_key_base`.
3. Run `provision.yml` (picks up `ssl-cert` group membership), then
   `certs.yml` (delivers cert+key), then `signaling_server.yml`.
4. `gen_release.sh`/`push_release.sh`/`switch_release.sh` for the slot —
   first switch starts the service and auto-migrates.
5. Register the server in the backend's signaling-server admin portal
   (`host` = `<ip>:4001`) and assign it to the application.
6. Rollback: `switch_release.sh` with an older release; for full removal,
   remove the slot's role outputs — no data migrations exist deploy-side.

## Open Questions

None — port, vault layout, and sqlite3 parity are confirmed.
