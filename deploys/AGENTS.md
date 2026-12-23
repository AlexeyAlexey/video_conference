# AGENTS.md

Ansible project (`provision/`) plus release scripts (`scripts/`) that deploy
the videoconference stack: the Phoenix backend (`backend` OTP release, OTP
app `:video_conference`), an HTTP/3 `stream_server`, a `signaling_server`,
and a Vite `frontend`. The layout follows FHS: releases under
`/opt/<app>/releases/` with an `/opt/<app>/current` symlink, env files under
`/etc/<app>/`, state under `/var/lib/<app>/`, frontend content under
`/var/www/frontend`. Each app runs as a dedicated user with a scoped polkit
rule — nothing runs as root.

## Commands

```bash
export ANSIBLE_VAULT_PASSWORD_FILE=<path-to-.vault_pass>   # required for vault secrets

# Ansible commands run from provision/ — playbook order matters, see Gotchas
cd provision
ansible-playbook -i hosts provision.yml   # app users, FHS dirs, polkit rules
ansible-playbook -i hosts certs.yml       # generate certs locally, distribute
ansible-playbook -i hosts backend.yml     # env file + backend.service
ansible-playbook -i hosts stream_server.yml  # env file + stream_server.service
ansible-playbook -i hosts signaling_server.yml  # env file + signaling_server.service
ansible-playbook -i hosts frontend.yml    # nginx + site config for the SPA
ansible-playbook -i hosts site.yml        # all five in order

# Release lifecycle — run from deploys/, authenticates as <app>@<host>
# (release_name optional on push/switch — defaults to the newest release)
scripts/gen_release.sh <app_repo_dir> <local_releases_dir>
scripts/push_release.sh <app> <host> <local_release_dir> [release_name]
scripts/switch_release.sh <app> <host> [release_name]

# Frontend variants (static site, no <app> arg) — export VITE_* first
scripts/gen_release_frontend.sh <frontend_repo_dir> <local_releases_dir>
scripts/push_release_frontend.sh <host> <local_release_dir> [release_name]
scripts/switch_release_frontend.sh <host> [release_name]

# Ad-hoc checks (from provision/)
ansible all -i hosts --list-hosts
ansible-playbook -i hosts <play>.yml --syntax-check
```

There is no CI, linter config, or test runner.

## Architecture

Four roles under `provision/roles/`, each per-slot and driven by group vars:

| Role | Playbook | What it does |
|---|---|---|
| `users` | `provision.yml` (`hosts: all`) | Creates the app user (key-only, home `/var/lib/<app>`) — ensuring each `app_extra_groups` group exists first (e.g. `ssl-cert`, which `certs.yml` would otherwise create too late) — the FHS dir tree, `polkitd`, and `/etc/polkit-1/rules.d/50-deploy-<app>.rules` granting `manage-units` on `<app>.service` for `start|stop|restart|try-restart|reload|reload-or-restart|try-reload-or-restart|reset-failed` — skipped for slots with no `app_service`; `/etc/sudoers.d/deploy-<app>` is removed unconditionally |
| `certs` | `certs.yml` (`hosts: backend,stream_server,signaling_server,frontend`) | Generates two EC (secp256r1) self-signed certs once on the control node under `provision/certs/` — `media.*` (12-day, SAN = stream host, WebTransport pinning limit) and `server.*` (validity pinned by the absolute `service_cert_not_after` default, SAN = service hosts) — plus `media.sha256`, the DER SHA-256 for the `cert_hash` admin record; pushes `media.*` only to `media_cert_hosts`, `server.*` only to `service_cert_hosts`, and removes each pair from machines that serve no slot of that kind |
| `backend` | `backend.yml` (`hosts: backend`) | Renders `/etc/backend/backend.env` (`root:backend 0640`), installs/enables `backend.service` |
| `stream_server` | `stream_server.yml` (`hosts: stream_server`) | Renders `/etc/stream_server/stream_server.env` (`root:stream_server 0640` — `MIX_ENV`, `HOST`, `PORT`, `SSL_KEY_PATH`, `SSL_CERT_PATH`, `STREAM_ADMIN_URL`), installs/enables `stream_server.service` (no `CAP_NET_BIND_SERVICE` — 4433 is unprivileged — but adds `NoNewPrivileges`) |
| `signaling_server` | `signaling_server.yml` (`hosts: signaling_server`) | Installs `sqlite3`, renders `/etc/signaling_server/signaling_server.env` (`root:signaling_server 0640` — `PHX_SERVER`, `PHX_HOST`, `PORT`, `DATABASE_PATH`, `SECRET_KEY_BASE`, `SIGNALING_ADMIN_URL`, `SIGNALING_SERVER_HOST`, `SSL_KEY_PATH`, `SSL_CERT_PATH` — no `MIX_ENV`), installs/enables `signaling_server.service` (same unit shape as stream_server — 4001 is unprivileged) |
| `frontend` | `frontend.yml` (`hosts: frontend`) | Installs nginx, renders `/etc/nginx/sites-available/frontend` (TLS on `:8443`, `root /var/www/frontend/current/app`, same-origin proxy of `/phones\|phone_book\|shared_link\|conference\|socket\|live` to the backend host), removes `sites-enabled/default`, enables+starts nginx |

`site.yml` imports the four playbooks in order.

## Conventions

- **Slot naming** — one name per app (`backend`, `stream_server`,
  `signaling_server`, `frontend`) used for the inventory group, user, `/opt`
  and `/etc` and `/var/lib` dirs, env file, systemd unit, and OTP release.
  `frontend` deviates: static content under `/var/www/frontend` (releases
  + `current` symlink), no env file, no unit, no polkit rule. The backend
  OTP *app* stays `:video_conference` internally.
- **`host` is a host variable** (set in `hosts`), not an Ansible magic
  variable — the public name used in templates/SANs. `ansible_host` is the
  SSH target.
- **Per-slot role config lives in `group_vars/<slot>`**: `app_name`,
  `app_service`, and optional overrides (`app_extra_groups`, `app_home`,
  `app_directories` — see `roles/users/defaults/main.yml`). Slots with
  secrets use the directory form (`group_vars/backend/`,
  `group_vars/signaling_server/` — `vars` + `vault`); slots without
  secrets can stay a flat `group_vars/<slot>.yml`.
- **Secrets use the vars/vault indirection**: `group_vars/<group>/vars`
  defines `name: "{{ vault_name }}"`; `vault` (ansible-vault encrypted) holds
  `vault_name`. Sensitive vars are scoped to their app group, not `all/`:
  `jwt_secret`, `secret_key_base`, `secret_key_to_encrypt_private_key` live
  in `group_vars/backend/`; `secret_key_base` in
  `group_vars/signaling_server/` is a separate group-scoped secret.
- Roles live under `provision/roles/`; generated cert/key material lands in
  `provision/certs/` on the control node (gitignored via `/certs/` +
  `*.crt`/`*.key`/`*.csr` in `provision/.gitignore`).
- Services are enabled + `daemon_reload`ed but **not started** by playbooks;
  the first `switch_release.sh` (or a manual `systemctl start`) brings them
  up. Exception: `roles/frontend` starts nginx — a static switch never
  touches a service, so nothing else would start it.
- Both certs land under `/etc/ssl/private|/etc/ssl/certs` owned
  `root:ssl-cert`, scoped by `media_cert_hosts` / `service_cert_hosts` in
  `roles/certs/defaults/main.yml`; TLS-terminating app users are in the
  `ssl-cert` group — except `frontend`, whose TLS terminator is nginx's
  root master reading `/etc/ssl/private` directly.
- The frontend has dedicated release scripts (`*_frontend.sh`): releases
  live under `/var/www/frontend` instead of `/opt/<app>`, a switch is the
  atomic `current` flip only — no env source, `bin/migrate`, or
  `systemctl` — and `gen_release_frontend.sh` forwards every exported
  `VITE_*` var as a Docker `--build-arg`.

## Gotchas

- **Run order is conventional, not enforced**: run `provision.yml →
  certs.yml → backend.yml → stream_server.yml → signaling_server.yml →
  frontend.yml` (or `site.yml`).
- **Cert hashes live in the DB**: WebTransport pinning cert hashes are
  served from the backend's stream_server admin records — no
  `HTTP3_SERVER_*` env vars. On renewal,
  On renewal, set the record's `cert_hash` in the admin portal to
  `cat provision/certs/media.sha256` (written by `certs.yml` next to
  `media.crt`) before restarting `stream_server.service` so the
  bad-creds window is just the restart.
- **stream_server env contract**: `MIX_ENV=prod` is required (the release's
  `runtime.exs` calls `System.fetch_env!("MIX_ENV")`), `HOST`/`PORT` come
  from inventory, and `stream_admin_url` in `group_vars/stream_server.yml`
  resolves the backend slot's `host` — a single-backend assumption. The
  public-key fetch also needs the app-side `stream_admin_req_opts` TLS fix
  (external prerequisite, see README).
- Two certs, two cadences (procedure in `README.md`): the 12-day
  self-signed media cert (`media.*`, `stream_server` only) renews by
  re-running `certs.yml` → set `cert_hash` in the admin portal → restart
  `stream_server` only. The service cert (`server.*`) is pinned by the
  absolute `service_cert_not_after` in `roles/certs/defaults/main.yml` —
  renew by bumping that date + `certs.yml`, then restart `backend` and
  `signaling_server` (both read cert/key at boot and won't pick up a
  rotated cert without it) and reload nginx.
- Env files are `root:<app> 0640` — config changes go through the playbook;
  deploy scripts intentionally cannot modify them.
- App users manage their unit via a polkit rule, not sudo —
  `sudo systemctl ...` as an app user no longer works; run `systemctl`
  verbs directly (semantic unit+verb matching, so flags like `--no-pager`
  don't break the grant). `daemon-reload`, `enable`, `mask`, `kill` stay
  root-only.
- `community.crypto` 3.x: cert generation uses `openssl_csr` +
  `x509_certificate` (`subject`/`subject_alt_name` were removed from
  `x509_certificate`); EC curve is `secp256r1`, key `type: ECC`.
- **signaling_server env contract**: no `MIX_ENV` (unlike stream_server,
  its runtime config doesn't fetch it); `SIGNALING_SERVER_HOST` renders
  `{{ host }}:{{ host_port }}` (`<ip>:4001`) and must equal the admin-portal
  record byte-for-byte — join tokens' `host` claim is checked against it.
  Clients reach `wss://<ip>:4001` directly, so users' browsers must accept
  the self-signed cert for `:4001` separately (exceptions are per
  host:port).
- `switch_release.sh` runs `bin/migrate` only when the release ships an
  executable one — `stream_server` releases have no database and skip it.
- Service-cert renewal pushes new cert/key to the frontend host, but nginx
  needs an explicit `systemctl reload nginx` (root SSH) — a cert change
  doesn't trigger the role's reload handler.
- `admin_ssh_pubkey_path` is an input var: `ADMIN_SSH_PUBKEY_PATH` env var or
  `-e admin_ssh_pubkey_path=...` (default `~/Documents/certs/lightnode.pub`).
- `provision/hosts` and `.vault_pass` are gitignored — keep them local.
