# Proposal

## Why

The `frontend` slot is the only app with no provisioned serving path: its
user and directories exist, but nothing serves the built site, the release
scripts assume an OTP app under `/opt` with a systemd unit and `bin/migrate`,
and there is no playbook beyond user creation. The frontend is static Vite
output — it needs a web server, not a service — so it needs its own variant
of the release contract.

## What Changes

- New `roles/frontend` + `frontend.yml` playbook: installs nginx on the
  frontend host and renders a site config serving
  `/var/www/frontend/current` over TLS on `:8443`, proxying API/websocket
  paths (`/phones`, `/phone_book`, `/shared_link`, `/conference`, `/socket`,
  `/live`) to the backend — same-origin, mirroring the repo's `nginx.conf`.
- The frontend gets dedicated release scripts
  (`gen_release_frontend.sh`, `push_release_frontend.sh`,
  `switch_release_frontend.sh`): releases live under
  `/var/www/frontend/releases/<ts>` with a `current` symlink; switching a
  static release is a symlink flip only — no env file, no migrate, no
  service restart. The service-backed scripts stay unchanged.
- `gen_release_frontend.sh` forwards `VITE_*` env vars as Docker `--build-arg`s; the
  frontend repo gains a `Dockerfile.deb12` (node base, `npm ci` + `npm run
  build`, `dist/` staged at `/app`). All `VITE_*` values derive from the
  frontend's own public origin (`https`, `host`, `8443`, `wss`) because
  nginx keeps the same-origin proxy.
- `frontend` joins `media_cert_hosts` and the `certs.yml` host list so nginx
  terminates TLS with the shared 12-day media cert.
- **BREAKING** (provision-side): the `frontend` slot loses its sudoers rule.
  The `users` role skips the rule when `app_service` is unset; frontend has
  no service to restart.
- `group_vars/frontend.yml` is cleaned up: stale vars (`listen_port`,
  `site_root`, `server_name`, `ssl_certificate*`) replaced by nginx listen
  port and backend upstream settings.

## Capabilities

### New Capabilities

- `frontend-serving`: the frontend slot is served by host nginx over TLS on
  a dedicated port, from `/var/www/frontend/current`, with same-origin
  proxying of dynamic paths to the backend; the release bundle is built
  with `VITE_*` matching that public origin.

### Modified Capabilities

- `app-release-deployment`: release delivery, activation, and restart
  requirements assume `/opt/<app>` plus a service; they need a
  static-content variant (`/var/www/frontend`, symlink-only activation, no
  migrate/restart).
- `server-provisioning`: the scoped-service-restart requirement assumes
  every app user owns a systemd service; it needs to scope sudoers to
  service-backed apps only, and the FHS layout needs the frontend releases
  tree under `/var/www/frontend`.

## Impact

- `deploys/`: new `roles/frontend`, `frontend.yml`, `site.yml` import,
  `certs.yml` + `roles/certs/defaults/main.yml` host lists,
  `roles/users` sudoers conditionality, `group_vars/frontend.yml` rewrite,
  new `scripts/*_frontend.sh` release trio, README/AGENTS.md.
- `frontend/` repo: new `Dockerfile.deb12` (cross-repo change, same pattern
  as the backend release rename).
- No changes to backend/stream_server/signaling_server code or config;
  backend keeps `:443`, frontend takes `:8443`.
