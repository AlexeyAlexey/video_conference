# Design

## Context

See `proposal.md` for motivation. Current state shaping this design: the
`frontend` slot already gets a user, `/var/www/frontend`, `/etc/frontend`,
and a sudoers rule (for a `frontend.service` that does not exist) from
`provision.yml`; `group_vars/frontend.yml` carries stale vars from an
earlier draft (`listen_port: 5173`, `site_root`, `server_name`,
`ssl_certificate*`); the release scripts assume an OTP release under `/opt`
with `bin/migrate` and a systemd restart; the frontend repo has a
multi-stage `Dockerfile` (node build → nginx serve) and an `nginx.conf`
that already implements the target serving model: TLS on `8443` plus a
same-origin proxy of backend paths.

## Goals / Non-Goals

**Goals:**

- `frontend` deployable end-to-end: `gen_release_frontend.sh` →
  `push_release_frontend.sh` → `switch_release_frontend.sh`.
- Host nginx serves `/var/www/frontend/current` on `https://<host>:8443`
  and proxies backend paths — one origin, one cert for the browser.
- Same release/rollback ergonomics as the OTP apps (timestamped releases,
  atomic `current` flip) minus the steps that don't apply (env, migrate,
  restart).

**Non-Goals:**

- Moving nginx in front of the backend (the deferred "one TLS edge" idea);
  backend keeps binding `:443` itself.
- Let's Encrypt / real CA — the shared self-signed media cert stays.
- Changing the frontend app's code, its `Dockerfile`, or `nginx.conf`
  beyond extracting a release-build Dockerfile.
- Cert-renewal automation; renewal keeps the README procedure
  (`certs.yml` re-run) plus an nginx reload.

## Decisions

### Host nginx serves the static site

An `apt`-installed nginx (root master, `www-data` workers) renders
`/etc/nginx/sites-available/frontend` → `sites-enabled` symlink, with
`root /var/www/frontend/current`. The frontend user owns content only; the
deploy needs no service restart because nginx resolves the symlink per
request. Alternatives rejected: a `frontend.service` running a static
server (adds a runtime to babysit for no gain, and a non-root service
can't read `root:ssl-cert` keys without group juggling); backend-served
static (contradicts the `/var/www` FHS split and the separate-user model).

### Port `8443`, same-origin proxy kept

Backend already binds `:443`; the repo's `nginx.conf` uses `8443 ssl`.
Keeping the proxy means the browser only ever talks to the frontend
origin, so all `VITE_*` values collapse to that origin and are derivable
from inventory — no second self-signed cert for users to accept.
Alternative — nginx owns `:443` and backend moves: rejected for this
round; it is the "one TLS edge" revisit the FHS design deferred, and would
touch backend env, signaling/stream expectations, and docs.

The site config is a host-adapted port of the repo's `nginx.conf`:
`ssl_certificate{,_key}` point at `/etc/ssl/certs/server.crt` /
`/etc/ssl/private/server.key`, `root` at `/var/www/frontend/current`, and
the upstream resolves the backend host via
`hostvars[groups['backend'][0]]` (`host` + `host_port`) so multi-host
inventories work — on a shared host it is the same public IP nginx already
knows, no `127.0.0.1` assumption.

### Media cert reused for frontend TLS

`frontend` joins `media_cert_hosts` and the `certs.yml` host list. The
cert's SAN already lists every slot's `host` IP, so one artifact serves
all TLS edges. Nginx's root master reads `/etc/ssl/private` directly —
the `frontend` user does **not** join `ssl-cert`. Alternative — a separate
frontend cert: rejected; doubles cert management while browsers must
accept a self-signed cert either way.

### Release pipeline gets a static variant

- `gen_release_frontend.sh`: forwards caller `VITE_*` env vars as
  `--build-arg`s (the rest of the script mirrors `gen_release.sh` — the
  frontend's `Dockerfile.deb12` stages `dist/` at `/app`, so
  `docker cp /app` and the tarball steps work as-is). Documented
  invocation exports the inventory-derived values.
- `push_release_frontend.sh` / `switch_release_frontend.sh`: hardcode the
  `/var/www/frontend` release root and drop the `<app>` argument —
  `frontend@<host>` is the SSH account.
- `switch_release_frontend.sh`: performs only the atomic `ln -sfn` +
  `mv -T` flip — no env source, no `bin/migrate`, no `systemctl`.
- The service-backed `gen/push/switch_release.sh` keep their existing
  `/opt/<app>` contract untouched — a split was chosen over per-slot
  branching so each script has a single, obvious contract.
- `release_name` is optional on push and switch (both variants): omitting
  it selects the newest timestamped release — locally under
  `<local_releases_dir>` for push, remotely under
  `<release-root>/releases/` for switch. Rollback stays explicit: pass the
  older timestamp.
- The tarball contains `dist/` content at `app/` (unchanged contract);
  nginx's `root` therefore points at
  `/var/www/frontend/current/app` — the release dir keeps the same
  `app/` wrapper as OTP releases.

Alternative — build locally with `npm ci`: rejected; Docker keeps node
off the control node, matching every other slot.

### `Dockerfile.deb12` in the frontend repo

Node-bookworm-slim base, `npm i -g npm@11.6.2 && npm ci` (the committed
lockfile rejects npm 12 — same pin as `Dockerfile`), `ARG VITE_*` +
`ENV` passthrough identical to `Dockerfile`, `npm run build`, `dist/`
copied to `/app`. The name stays `Dockerfile.deb12` purely as the
release-build contract even though the base is node, not Debian 12
necessarily — consistency beats literal accuracy here; noted in its
header comment.

### Sudoers becomes conditional on `app_service`

`roles/users` skips the sudoers task when `app_service` is undefined or
empty; `group_vars/frontend.yml` drops it. Frontend deploys then need
zero privilege — the only SSH caller privilege that ever mattered was the
service restart, which static switching doesn't have. Alternative —
grant `systemctl reload nginx`: rejected; nothing in a routine deploy
needs it (config changes are root playbook runs), and it widens the
user's reach for a hypothetical.

### `/etc/frontend` dropped

No env file is needed — frontend config is build-time. `app_directories`
for the slot becomes `/var/www/frontend` + `/var/www/frontend/releases`
(both `frontend:www-data 0750`); the `/etc/frontend` entry is removed.

### group_vars rewrite

Replace stale vars with what the nginx template needs:

```yaml
app_name: frontend
# no app_service -> no sudoers rule
app_home: /var/www/frontend
app_directories:
  - { path: /var/www/frontend,           owner: frontend, group: www-data, mode: '0750' }
  - { path: /var/www/frontend/releases,  owner: frontend, group: www-data, mode: '0750' }
frontend_listen_port: 8443
backend_scheme: https   # upstream protocol
```

`server_name` resolves from `host`; the upstream from the backend
group's `host`/`host_port`.

### Nginx lifecycle deviates from the app-unit convention

App units are enabled-but-not-started (first `switch_release.sh` brings
them up). Nginx has no such trigger — the static switch never touches a
service — so `roles/frontend` enables **and starts** nginx. The Debian
`sites-enabled/default` `:80` site is removed so the host doesn't expose a
stock welcome page; only `:8443` serves. Alternative — leave `default`
and/or don't start nginx: rejected; nothing else would ever start it,
and an open `:80` placeholder is pure surface.

## Risks / Trade-offs

- **[VITE_* drift between build and inventory]** → the values are
  inventory-derivable but passed by the caller; README documents the exact
  `VITE_*` exports, and a wrong build is recoverable (rebuild + switch —
  no state involved).
- **[nginx started before any release exists]** → it serves 404s/502s
  until the first switch; harmless, and `current` is only created by a
  release.
- **[12-day cert governs the user-facing site too]** → renewal re-runs
  `certs.yml` + reloads nginx; same cadence the backend already needs.
- **[Debian default site removal assumes stock nginx layout]** → the task
  only removes the `sites-enabled/default` symlink; a host without it is
  unaffected.
- **[Cross-group hostvar for upstream]** → assumes a single backend host
  (`groups['backend'][0]`); true today and consistent with the rest of the
  project's one-host-per-slot model.

## Migration Plan

1. Add `Dockerfile.deb12` in the frontend repo.
2. Update `deploys/`: users role conditionality, `group_vars/frontend.yml`,
   `roles/frontend`, `frontend.yml`, `site.yml`, `certs.yml` +
   `media_cert_hosts`, the three scripts, README/AGENTS.md.
3. Run `provision.yml` (drops the stale sudoers file explicitly — the role
   removes `/etc/sudoers.d/deploy-frontend` when `app_service` is unset),
   then `certs.yml`, then `frontend.yml`.
4. Build + deploy: export `VITE_*` for the frontend origin, run
   `gen_release_frontend.sh ../frontend …`, `push_release_frontend.sh
   <host> …`, `switch_release_frontend.sh <host> …`.
5. Rollback: `switch_release_frontend.sh` with an older timestamp.

## Open Questions

- Whether shared links should eventually move to `:443`-clean URLs — a
  product concern folded into the deferred one-TLS-edge revisit, not this
  change.
