# Design

## Context

See `proposal.md` for motivation. Current state that shapes this design: a
Capistrano-style release flow already exists as shell scripts
(`gen_release.sh` → `copy_to_remote.sh` → `switch_to_release.sh` producing
timestamped release dirs plus a symlink flip, migrate, restart); the Ansible
project under `ansible/videoconference/` provisions env files and systemd
units under `/home/*` with `User=root`. Apps may share one server or be split
across servers with different IPs; the only guaranteed starting point is a
host with a static IP and a deploy admin pubkey (configurable, default
`~/Documents/certs/lightnode.pub`). The media cert must stay ≤13 days for
WebTransport `serverCertificateHashes` pinning.

## Goals / Non-Goals

**Goals:**

- One `deploys/` at the monorepo root: playbooks, roles, `group_vars/`,
  inventory, scripts, README — the single place deployment lives.
- A `provision.yml` run as root that creates all four app users + FHS trees +
  sudoers on every host, so later apps only need their own env/unit role.
- `backend` deployed end-to-end: dirs, env, unit, release scripts.
- Multi-host inventory: per-group `ansible_host`; certs generated on the
  control node and distributed, so nothing assumes a shared filesystem.
- Keep the proven release contract: `releases/<ts>` + `current` symlink +
  migrate + restart.

**Non-Goals:**

- env/unit playbooks for `stream_server`, `signaling_server`, `frontend`
  (README documents the recipe instead).
- Cert renewal automation — README documents re-running `certs.yml`.
- `signaling_server` release tooling (no Dockerfile/`rel/` overlays yet —
  prerequisite for its future change, recorded in README).
- Changing app code; Docker images stay the build mechanism.
- Let's Encrypt / real CA certs; self-signed remains.

## Decisions

### FHS mapping

App bundle → `/opt`, config → `/etc`, variable state → `/var/lib`, web
content → `/var/www`. `/srv` was considered and rejected: FHS scopes it to
data *served by* the system; the app bundle is installed software, which is
`/opt`'s definition. `/var/www` follows Debian's own web-content convention
and is what nginx configs expect.

```
/opt/<app>/releases/<ts>/app/    <app>:<app> 0750   immutable releases
/opt/<app>/current -> ...                           atomic switch
/etc/<app>/<app>.env             root:<app> 0640    EnvironmentFile
/etc/ssl/certs|private/*         root:ssl-cert      TLS material
/var/lib/<app>/                  <app>:<app> 0750   sqlite DBs + HOME
/var/www/frontend/               frontend:www-data  static releases
/etc/systemd/system/<app>.service
/etc/sudoers.d/deploy-<app>      NOPASSWD: systemctl restart|start|stop <app>
```

Alternative considered — keep `/home/<app>`: rejected, it conflates login
home, app code, and data, and is what the user asked to leave.

### One user, two roles

The deploy user is also the runtime user (`User=<app>` in the unit).
Alternative — separate deploy and runtime users: rejected; doubles account
management for no real gain at this scale. The env file is `root:<app> 0640`
so the running app can read but not rewrite its secrets; only the root-run
playbook modifies config.

### Privileged port via capability

`backend.service` binds `:443` with `AmbientCapabilities=CAP_NET_BIND_SERVICE`
instead of running as root or hiding behind nginx. Alternative — nginx
reverse-proxy in front of the backend: rejected for this round; backend
already terminates TLS itself (current model), and WebTransport/QUIC can't
ride behind nginx anyway, so stream_server would still need its own cert.
Revisit if cert hygiene later favors one TLS edge.

### Certs on the control node

Certs/keys generate once on the control node (`delegate_to: localhost`),
then `copy` pushes each piece only to hosts that need it. Rationale: the old
model read the cert off the videoconference host's filesystem to compute
`cert_hash` — an implicit same-host dependency that breaks across servers.
Backend still derives `HTTP3_SERVER_CERT_HASH` from the media cert file pushed
to it — deliberately the *same* 12-day cert everywhere for now; the hash-flow
redesign is deferred to the stream_server deploy change and recorded in
README + AGENTS.md.

### Slot naming

One name per slot — `backend`, `stream_server`, `signaling_server`,
`frontend` — used for the user, all directories, env file, unit, and the OTP
release. The backend release is renamed `backend` via a `releases:` entry in
`backend/mix.exs`; the OTP app stays `:video_conference` (so `config
:video_conference`, `otp_app`, and `Application.get_env(:video_conference)`
are untouched — only the release/binary name changes). `rel/overlays/
bin/{server,migrate}` and the Dockerfiles follow to `bin/backend` /
`rel/backend`. Alternative — keep `video_conference` naming: rejected per
user; uniform slot names make the add-an-app recipe mechanical.

### Env files root-managed, vault pattern kept

`group_vars/<group>/vars` + `vault` indirection stays. New vault secret:
`vault_secret_key_to_encrypt_private_key` → `SECRET_KEY_TO_ENCRYPT_PRIVATE_KEY`.

### Playbook roles

- `users` — parameterized per-slot provisioning (user, groups, dirs, pubkey,
  sudoers)
- `certs` — control-node generation + per-host distribution
- `backend` — dirs, env template, unit, enable

`site.yml` order: `provision → certs → backend`. Separate playbooks per app
group keep multi-host runs targeted.

## Risks / Trade-offs

- **[12-day cert silently expires]** → README documents re-running
  `certs.yml` + restarts; renewal automation deferred, known gap.
- **[Deploy user + CAP_NET_BIND_SERVICE widens the surface slightly]** →
  capability is ambient-only for the service process; user still can't write
  `/etc` or other apps' dirs.
- **[Env file not writable by deploy user means config changes need root]**
  → intended: config is root-managed via playbook; deploys only ship releases.
- **[Services not auto-started]** → units are enabled + `daemon_reload`ed;
  first `switch_release.sh` run (or a `systemctl start`) brings them up.
- **[BEAM needs writable HOME]** → unit sets `HOME=/var/lib/<app>` (erlang
  cookie); missed this and the release fails to start.
- **[Moving the ansible project loses nothing but paths]** → git history
  preserved via `git mv`-style relocation; `ansible/videoconference/` removed.

## Migration Plan

1. Create `deploys/` at repo root; move ansible project content in
   (roles rewritten rather than carried over — old roles encode `/home/*`
   paths and `http3_server` naming).
2. On the host: run `provision.yml`, `certs.yml`, `backend.yml` in order.
3. Deploy a release via `deploys/scripts/`; verify `backend.service` runs as
   `backend` and binds `:443`.
4. Old `/home/*` dirs and `video_conference.service`/`http3_server.service`
   are left in place on the host (nothing auto-removes them); README lists
   the manual cleanup steps.
5. Rollback: previous releases stay under `/opt/<app>/releases/` — repoint
   `current` and restart.

## Open Questions

- Whether `deploys/` keeps the name `deploys/` or the user prefers another —
  taken as confirmed from the discussion.
- Exact `SIGNALING_ADMIN_URL`/`STREAM_ADMIN_URL` wiring when those playbooks
  arrive — values are inventory-derived, mechanics unchanged.
