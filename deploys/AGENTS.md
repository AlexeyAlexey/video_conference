# AGENTS.md

Ansible project (`provision/`) plus release scripts (`scripts/`) that deploy
the videoconference stack: the Phoenix backend (`backend` OTP release, OTP
app `:video_conference`), an HTTP/3 `stream_server`, a `signaling_server`,
and a Vite `frontend`. The layout follows FHS: releases under
`/opt/<app>/releases/` with an `/opt/<app>/current` symlink, env files under
`/etc/<app>/`, state under `/var/lib/<app>/`, frontend content under
`/var/www/frontend`. Each app runs as a dedicated user with a scoped sudoers
rule — nothing runs as root.

## Commands

```bash
export ANSIBLE_VAULT_PASSWORD_FILE=<path-to-.vault_pass>   # required for vault secrets

# Ansible commands run from provision/ — playbook order matters, see Gotchas
cd provision
ansible-playbook -i hosts provision.yml   # app users, FHS dirs, sudoers
ansible-playbook -i hosts certs.yml       # generate certs locally, distribute
ansible-playbook -i hosts backend.yml     # env file + backend.service
ansible-playbook -i hosts frontend.yml    # nginx + site config for the SPA
ansible-playbook -i hosts site.yml        # all four in order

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
| `users` | `provision.yml` (`hosts: all`) | Creates the app user (key-only, home `/var/lib/<app>`), the FHS dir tree, and `/etc/sudoers.d/deploy-<app>` scoped to `systemctl start|stop|restart|status <service>` — skipped (and the file removed) for slots with no `app_service` |
| `certs` | `certs.yml` (`hosts: backend,stream_server,frontend`) | Generates the 12-day EC (secp256r1) self-signed media cert once on the control node under `provision/certs/`, then pushes cert+key only to hosts that terminate TLS |
| `backend` | `backend.yml` (`hosts: backend`) | Renders `/etc/backend/backend.env` (`root:backend 0640`), installs/enables `backend.service` |
| `frontend` | `frontend.yml` (`hosts: frontend`) | Installs nginx, renders `/etc/nginx/sites-available/frontend` (TLS on `:8443`, `root /var/www/frontend/current/app`, same-origin proxy of `/phones\|phone_book\|shared_link\|conference\|socket\|live` to the backend host), removes `sites-enabled/default`, enables+starts nginx |

`site.yml` imports the four playbooks in order.

## Conventions

- **Slot naming** — one name per app (`backend`, `stream_server`,
  `signaling_server`, `frontend`) used for the inventory group, user, `/opt`
  and `/etc` and `/var/lib` dirs, env file, systemd unit, and OTP release.
  `frontend` deviates: static content under `/var/www/frontend` (releases
  + `current` symlink), no env file, no unit, no sudoers rule. The backend
  OTP *app* stays `:video_conference` internally.
- **`host` is a host variable** (set in `hosts`), not an Ansible magic
  variable — the public name used in templates/SANs. `ansible_host` is the
  SSH target.
- **Per-slot role config lives in `group_vars/<slot>`**: `app_name`,
  `app_service`, and optional overrides (`app_extra_groups`, `app_home`,
  `app_directories` — see `roles/users/defaults/main.yml`).
- **Secrets use the vars/vault indirection**: `group_vars/<group>/vars`
  defines `name: "{{ vault_name }}"`; `vault` (ansible-vault encrypted) holds
  `vault_name`. Sensitive vars are scoped to their app group, not `all/`:
  `jwt_secret`, `secret_key_base`, `secret_key_to_encrypt_private_key` live
  in `group_vars/backend/`.
- Roles live under `provision/roles/`; generated cert/key material lands in
  `provision/certs/` on the control node (gitignored via `/certs/` +
  `*.crt`/`*.key`/`*.csr` in `provision/.gitignore`).
- Services are enabled + `daemon_reload`ed but **not started** by playbooks;
  the first `switch_release.sh` (or a manual `systemctl start`) brings them
  up. Exception: `roles/frontend` starts nginx — a static switch never
  touches a service, so nothing else would start it.
- The media key/cert go to `/etc/ssl/private|/etc/ssl/certs` owned
  `root:ssl-cert`; TLS-terminating app users are in the `ssl-cert` group —
  except `frontend`, whose TLS terminator is nginx's root master reading
  `/etc/ssl/private` directly.
- The frontend has dedicated release scripts (`*_frontend.sh`): releases
  live under `/var/www/frontend` instead of `/opt/<app>`, a switch is the
  atomic `current` flip only — no env source, `bin/migrate`, or
  `systemctl` — and `gen_release_frontend.sh` forwards every exported
  `VITE_*` var as a Docker `--build-arg`.

## Gotchas

- **Run order is conventional, not enforced**: run `provision.yml →
  certs.yml → backend.yml → frontend.yml` (or `site.yml`).
- **Cert hashes live in the DB**: WebTransport pinning cert hashes are served
  from the backend's stream_server admin records — no `HTTP3_SERVER_*` env
  vars. How stream_server's cert hash gets refreshed on cert renewal is
  deferred to the stream_server deploy change.
- The media cert is a 12-day self-signed cert — renew by re-running
  `certs.yml` then `backend.yml` (procedure in `README.md`).
- Env files are `root:<app> 0640` — config changes go through the playbook;
  deploy scripts intentionally cannot modify them.
- `community.crypto` 3.x: cert generation uses `openssl_csr` +
  `x509_certificate` (`subject`/`subject_alt_name` were removed from
  `x509_certificate`); EC curve is `secp256r1`, key `type: ECC`.
- `stream_server`, `signaling_server` get users/dirs/sudoers but have no
  env/unit roles yet — see the README's add-an-app recipe.
  `signaling_server` additionally lacks a Dockerfile/`rel/` overlays.
- Cert renewal pushes new cert/key to the frontend host, but nginx needs an
  explicit `systemctl reload nginx` (root SSH) — a cert change doesn't
  trigger the role's reload handler.
- `admin_ssh_pubkey_path` is an input var: `ADMIN_SSH_PUBKEY_PATH` env var or
  `-e admin_ssh_pubkey_path=...` (default `~/Documents/certs/lightnode.pub`).
- `provision/hosts` and `.vault_pass` are gitignored — keep them local.
