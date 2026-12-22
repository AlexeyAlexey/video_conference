# Design

## Context

See proposal.md — Why. The `stream_server` slot is half-provisioned: the
`users` role already creates its user, FHS dirs, and sudoers rule (driven
by `group_vars/stream_server.yml`), and the `certs` role already delivers
the media cert/key to it. What is missing is the per-app layer the
`backend` slot has — env file, systemd unit, playbook — plus two cross-app
wirings: `switch_release.sh` assumes every release ships `bin/migrate`,
and the `stream_servers.cert_hash` record in the backend's
`stream_server_admin.db` must track the 12-day media cert or WebTransport
clients get rejected after every rotation.

The stream_server release (`../stream_server`) is a `mix release` OTP app
whose `config/runtime.exs` requires env: `MIX_ENV`, `HOST`, `PORT`,
`SSL_CERT_PATH`, `SSL_KEY_PATH`, `STREAM_ADMIN_URL`. It binds QUIC on
`HOST:PORT` via a Rust NIF (`wtransport`), and verifies client JWTs by
fetching public keys from the backend at
`STREAM_ADMIN_URL <> /stream-server-admin/api/public/stream-server/public-key`.
The endpoint is unauthenticated by design (`2026-12-21` change in the app
repo) — no API-key env vars belong in the env file.

## Goals / Non-Goals

**Goals:**
- `ansible-playbook -i hosts stream_server.yml` leaves a host where
  `gen_release.sh → push_release.sh → switch_release.sh` work end to end
  with the existing generic scripts.
- Cert rotation keeps stream_server reachable: cert material, the admin DB
  `cert_hash`, and the running service move together.
- Everything Ansible/script-side lives in this repo; app-repo changes are
  documented prerequisites, not tasks executed here.

**Non-Goals:**
- Changing the stream_server or backend source. The `stream_admin_req_opts`
  TLS fix is a prerequisite change owned by the stream_server repo; the
  admin UI registration flow is owned by the backend repo.
- Firewall/UDP-opening automation (nothing in the project manages a
  firewall), multi-hash cert rotation, or the `signaling_server` slot.

## Decisions

- **Mirror `roles/backend`, minus DB and capability.** A new
  `roles/stream_server` renders `stream_server.env.j2` and
  `stream_server.service.j2` and enables the unit — same structure,
  `root:<app> 0640` env, same sandboxing. Dropped: the sqlite install
  (no database) and `AmbientCapabilities=CAP_NET_BIND_SERVICE` (4433 is
  unprivileged, so `NoNewPrivileges=yes` becomes safe and is added).
  `ExecStart` uses `bin/stream_server start` — the canonical release
  script; `rel/bin/server` only sets a vestigial `STREAM_SERVER=true`.
  Alternatives: a shared parametrized role — rejected, the two roles
  diverge enough (env contract, capability, extra packages) that a
  template-param role would be premature abstraction.

- **`HOST={{ host }}`, `PORT={{ host_port }}`.** Bind the public IP from
  inventory, matching backend's `PHX_HOST={{ host }}` convention; the
  advertised address lives in the admin DB record, not the env.
  Alternative: `0.0.0.0` — more NAT-tolerant but hides intent; revisit if
  a host ever lacks the public IP on an interface.

- **`STREAM_ADMIN_URL` computed from inventory.** In
  `group_vars/stream_server.yml`:
  `stream_admin_url: "https://{{ hostvars[groups['backend'][0]]['host'] }}"`
  — single source of truth (the backend slot's `host`), https origin only
  (the app appends the full route). Assumes one backend host; documented.

- **Guard the migrate step in `switch_release.sh`.**
  `[ -x "$remote/current/app/bin/migrate" ] && ...` keeps one generic
  script, is entirely inside this repo, and matches the spec wording
  ("database-backed release"). Alternative: a no-op `rel/bin/migrate`
  overlay in the app repo — uniform release interface but splits this
  change across two repos; rejected for self-containment.

- **Cert-hash refresh: script, DB-first ordering.** New
  `scripts/refresh_stream_cert_hash.sh <backend_host> <stream_host>:<port>`:
  computes `openssl x509 -in provision/certs/server.crt -outform DER |
  sha256sum` on the control node (the canonical artifact just pushed),
  then SSHes as `backend@<backend_host>`, sources
  `/etc/backend/backend.env`, and runs
  `bin/backend eval` to `Repo.get_by!(StreamServer, host: <host:port>)` →
  `StreamServers.edit_stream_server_cert_hash(id, hash)`. The DB is
  updated *before* `stream_server.service` restarts: old-hash creds fail
  against the new cert either way, but DB-first bounds the bad window to
  the service restart latency. Alternatives: fold into `certs.yml` (a
  play on the backend host running eval via `become_user: backend`) —
  viable, but a script matches the repo's renewal-is-operator-driven
  style and keeps `certs.yml` pure; manual admin-UI edit — stays the
  documented fallback, unacceptable as the only path at 12-day cadence.

- **Registration stays manual and documented.** The
  `init.stream_server_admin.stream_server` Mix task does not ship in the
  release; README documents creating the record via the admin portal UI
  (`host` = `<public-ip>:4433` — the URI is built as
  `"https://" <> host`), assigning the application, and pasting the
  initial `cert_hash`. Scripting first-time registration is out of scope.

## Risks / Trade-offs

- [Req TLS verification fails against the backend's self-signed cert →
  every client auth fails] → Prerequisite change in the stream_server repo
  configures `stream_admin_req_opts` (recommended: pin the media cert as
  CA via `cacerts`/`cacertfile` from `SSL_CERT_PATH`, not `verify_none`).
  The env contract is unaffected by which fix lands; this change proceeds
  but auth is broken until the app-side fix ships.
- [Cert/hash skew window at each 12-day rotation] → DB-first ordering
  bounds it to the restart; future hardening is serving old+new hashes in
  `serverCertificateHashes` (backend/frontend change, out of scope).
- [`stream_admin_url` assumes one backend host] → documented; indexing
  `groups['backend'][0]` is consistent with the single-backend inventory.
- [A renamed/missing env var crashes the release at boot via
  `fetch_env!`] → the template pins all six vars; boot-time failure is
  loud and immediate.
- [UDP/4433 blocked by a host/cloud firewall] → ops checklist item in
  README; the project manages no firewall rules.

## Migration Plan

Fresh host, in order:

1. `provision.yml` (existing — user, dirs, sudoers), `certs.yml`
   (existing — cert/key to the host), `backend.yml` (existing).
2. `stream_server.yml` (new — env + unit, enabled not started).
3. Release: `gen_release.sh ../stream_server <dir>` → `push_release.sh
   stream_server <host> <dir>` → `switch_release.sh stream_server <host>`.
4. One-time registration in the backend admin portal: create the stream
   server with `host=<public-ip>:4433`, assign the application, set the
   initial cert hash.
5. Renewal: `certs.yml` → `refresh_stream_cert_hash.sh` →
   `sudo systemctl restart stream_server` (or `switch_release.sh`), plus
   the existing backend restart / nginx reload steps.

Rollback: `switch_release.sh` with an older timestamp for releases;
env/unit changes roll back by re-editing vars and re-running the playbook.

## Open Questions

- Whether the app-side `stream_admin_req_opts` fix lands as cert pinning
  or `verify_none` — either satisfies this design; the env contract is
  identical.
- Whether `serverCertificateHashes` grows multi-hash support later,
  removing the renewal race entirely.
