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
ansible-playbook -i hosts provision.yml   # users/dirs/polkit — one play per slot (--limit <slot> narrows to one app)
ansible-playbook -i hosts certs.yml       # per-slot leaf keys/CSRs on ca_local -> sign -> distribute + trust
ansible-playbook -i hosts backend.yml     # users + env file + backend.service
ansible-playbook -i hosts stream_server.yml  # users + env file + stream_server.service
ansible-playbook -i hosts signaling_server.yml  # users + env file + signaling_server.service
ansible-playbook -i hosts frontend.yml    # users + nginx + site config for the SPA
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

Six roles under `provision/roles/`, each per-slot and driven by slot files
(`slots/<slot>` loaded via `vars_files` on that slot's plays):

| Role | Playbook | What it does |
|---|---|---|
| `users` | `provision.yml` (one `hosts: <slot>` play per slot) + embedded in every app playbook (`roles: [users, <slot>]`) | Creates the app user (key-only, home `/var/lib/<app>`) — ensuring each `app_extra_groups` group exists first (e.g. `ssl-cert`, which `certs.yml` would otherwise create too late) — the FHS dir tree, `polkitd`, and `/etc/polkit-1/rules.d/50-deploy-<app>.rules` granting `manage-units` on `<app>.service` for `start|stop|restart|try-restart|reload|reload-or-restart|try-reload-or-restart|reset-failed` — skipped for slots with no `app_service`; `/etc/sudoers.d/deploy-<app>` is removed unconditionally |
| `certs` | `certs.yml` (two plays: `ca_local` → `all`) | Phase-split role included via `tasks_from: sign\|distribute`. Sign: on the single `ca_local` host, bootstraps a `CA:TRUE` root (key `0600` `ca_local` under `/var/lib/ca_local/`, pinned by `ca_not_after`), generates each leaf's key+CSR under `/var/lib/ca_local/leaves/<leaf>/` as `ca_local` (SAN = `localhost`,`127.0.0.1`,every `host` in all consuming slots' groups — slots→leaf map is `tls_slot_leaf`, `signaling_server` serves the `frontend` leaf), and signs `provider: ownca` — the `media_cert_leaf` (`stream_server`) `+12d` every run, others pinned by `service_cert_not_after`; issues `<leaf>.key`+`<leaf>.crt` to `provision/certs/issued/` + regenerates `media.sha256`. Distribute: pushes each leaf pair to every host in its consuming groups (`cert_leaves` = `group_names` ∩ `tls_slots` mapped through `tls_slot_leaf`), removes stale material keyed on `ansible_host` (`cert_leaf_machines`), installs `ca_local.crt` into every host's system trust store (`update-ca-certificates`) |
| `backend` | `backend.yml` (`hosts: backend`) | Renders `/etc/backend/backend.env` (`root:backend 0640`), installs/enables `backend.service` |
| `stream_server` | `stream_server.yml` (`hosts: stream_server`) | Renders `/etc/stream_server/stream_server.env` (`root:stream_server 0640` — `MIX_ENV`, `HOST`, `PORT`, `SSL_KEY_PATH`, `SSL_CERT_PATH`, `STREAM_ADMIN_URL`), installs/enables `stream_server.service` (no `CAP_NET_BIND_SERVICE` — 4433 is unprivileged — but adds `NoNewPrivileges`) |
| `signaling_server` | `signaling_server.yml` (`hosts: signaling_server`) | Installs `sqlite3`, renders `/etc/signaling_server/signaling_server.env` (`root:signaling_server 0640` — `PHX_SERVER`, `PHX_HOST`, `PORT`, `DATABASE_PATH`, `SECRET_KEY_BASE`, `SIGNALING_ADMIN_URL`, `SIGNALING_SERVER_HOST`, `SSL_KEY_PATH`, `SSL_CERT_PATH` — no `MIX_ENV`), installs/enables `signaling_server.service` (same unit shape as stream_server — 4001 is unprivileged) |
| `frontend` | `frontend.yml` (`hosts: frontend`) | Installs nginx, renders `/etc/nginx/sites-available/frontend` (TLS on `:8443`, `root /var/www/frontend/current/app`, same-origin proxy of `/phones\|phone_book\|shared_link\|conference\|socket\|live` to the backend host), removes `sites-enabled/default`, enables+starts nginx |

`site.yml` imports the six playbooks in order.

## Conventions

- **Slot naming** — one name per app (`backend`, `stream_server`,
  `signaling_server`, `frontend`) used for the inventory group, user, `/opt`
  and `/etc` and `/var/lib` dirs, env file, systemd unit, and OTP release.
  `frontend` deviates: static content under `/var/www/frontend` (releases
  + `current` symlink), no env file, no unit, no polkit rule. `ca_local`
  deviates further: no service at all — just a user owning the local CA
  under `/var/lib/ca_local/` (`leaves/` + `issued/`). The backend
  OTP *app* stays `:video_conference` internally.
- **`host` is a host variable** (set in `hosts`), not an Ansible magic
  variable — the public name used in templates/SANs. `ansible_host` is the
  SSH target. `host_port` is **slot config** (in `slots/<slot>`), not a
  host var — it would collide on co-located hosts.
- **Per-slot role config lives in `slots/<slot>`**, loaded via
  `vars_files` on that slot's plays — group vars merge per host, which
  breaks co-location, so slot config must not live there. Contents:
  `app_name`,
  `app_service`, `host_port`, and optional overrides (`app_extra_groups`,
  `app_home`, `app_directories` — see `roles/users/defaults/main.yml`).
  Slots with secrets use the directory form (`slots/backend/`,
  `slots/signaling_server/` — `vars` + `vault`); slots without secrets
  stay a flat `slots/<slot>.yml`. Every slot-scoped play MUST declare its
  slot file — vars from an earlier play persist on the host object, so a
  missing `vars_files` silently inherits stale values.
- **Secrets use the vars/vault indirection**: `slots/<slot>/vars` defines
  `name: "{{ vault_name }}"`; `vault` (ansible-vault encrypted) holds
  `vault_name`. Sensitive vars are scoped to their app slot, not `all/`:
  `jwt_secret`, `secret_key_base`, `secret_key_to_encrypt_private_key` live
  in `slots/backend/`; `secret_key_base` in `slots/signaling_server/` is a
  separate slot-scoped secret.
- Roles live under `provision/roles/`; issued leaf key+cert pairs and
  `ca_local.crt` stage in `provision/certs/issued/` on the control node
  (gitignored via `/certs/` + `*.crt`/`*.key`/`*.csr` in
  `provision/.gitignore`). Leaf keys transit here on their way from the
  CA host to slot hosts — persistent copies exist only on the CA host
  (`0600 ca_local`) and on hosts serving the slot.
- Services are enabled + `daemon_reload`ed but **not started** by playbooks;
  the first `switch_release.sh` (or a manual `systemctl start`) brings them
  up. Exception: `roles/frontend` starts nginx — a static switch never
  touches a service, so nothing else would start it.
- Leaf keys+certs are generated and signed on the `ca_local` host as
  `ca_local`, then distributed to `/etc/ssl/private/<leaf>.key` and
  `/etc/ssl/certs/<leaf>.crt` on every host in the leaf's consuming
  groups, both `root:ssl-cert`; the slot→leaf map is `tls_slot_leaf` in
  `roles/certs/defaults/main.yml` — `signaling_server` serves the
  `frontend` leaf (no `signaling_server.*` exists), and `media_cert_leaf`
  marks the WebTransport leaf. TLS-terminating app users are in the
  `ssl-cert` group — except `frontend`, whose TLS terminator is nginx's
  root master reading `/etc/ssl/private` directly. `ca_local.crt` also
  lands in every managed host's system trust store
  (`/usr/local/share/ca-certificates/` + `update-ca-certificates`); end
  users import it once in place of per `host:port` exceptions.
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
  `HTTP3_SERVER_*` env vars. On renewal, set `cert_hash` on **every**
  stream-server record in the admin portal to
  `cat provision/certs/media.sha256` (regenerated by `certs.yml` from the
  freshly signed media leaf — one value covers all stream hosts since
  they share the leaf) before restarting `stream_server.service` so the
  bad-creds window is just the restart.
- **stream_server env contract**: `MIX_ENV=prod` is required (the release's
  `runtime.exs` calls `System.fetch_env!("MIX_ENV")`), `HOST`/`PORT` come
  from inventory + slot vars, and `stream_admin_url` in
  `slots/stream_server.yml` resolves the backend slot's `host` — a
  single-backend assumption (`groups['backend'][0]`). The
  public-key fetch also needs the app-side `stream_admin_req_opts` TLS fix
  (external prerequisite, see README).
- One CA plus two leaf cadences, all leaves shared per slot (procedures
  in `README.md`): the 12-day CA-signed media leaf (`stream_server.*`)
  re-issues on every `certs.yml` run → set `cert_hash` on every stream
  record in the admin portal → restart `stream_server` only (its QUIC
  listener snapshots the cert at startup — unlike the `:ssl` PEM cache on
  the other apps, it does NOT re-read the leaf on change). The other
  slots' leaves (`backend.*`, `signaling_server.*`, `frontend.*`) are
  pinned by the absolute `service_cert_not_after` in
  `roles/certs/defaults/main.yml` — renew by bumping that date +
  `certs.yml` — `backend` and `signaling_server` pick up the new leaf on
  their own (Erlang's `:ssl` PEM cache re-reads cert/key files on change;
  verified live), only nginx needs `systemctl reload nginx`. The `ca_local` root is pinned by `ca_not_after` (~10y) — bump it
  to renew the cert, or delete `ca_local.key`+`ca_local.crt` on the CA
  host to rotate the key and re-issue every leaf; users re-import
  `ca_local.crt` once.
- **Leaf naming/membership**: leaves are `<leaf>.key`/`.crt` (leaf ==
  slot name unless aliased via `tls_slot_leaf`) — old per-host
  `server.*`/`media.*` material and leaves orphaned by an alias change
  (e.g. `signaling_server.*`) are removed by the playbook. A leaf's SAN
  covers every `host` in its consuming slots' groups, so changing
  membership re-issues the leaf automatically on the next `certs.yml`
  run.
- The `ca_local` inventory group must contain exactly one host — `certs.yml`
  fails early otherwise. The CA key is `0600` `ca_local` under
  `/var/lib/ca_local/` and exists only there; signing runs via
  `become_user: ca_local`, never SSH. `*_not_before`/`_not_after` are both
  pinned absolutely because `x509_certificate` compares timestamps under
  `ignore_timestamps: false` — a relative `+0s` `not_before` would force
  re-issuance on every run.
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
  Clients reach `wss://<ip>:4001` directly — covered by the same
  `ca_local.crt` import as every other endpoint.
- `switch_release.sh` runs `bin/migrate` only when the release ships an
  executable one — `stream_server` releases have no database and skip it.
- Service-leaf renewal pushes a new cert to the frontend host, but nginx
  needs an explicit `systemctl reload nginx` (root SSH) — a cert change
  doesn't trigger the role's reload handler.
- `admin_ssh_pubkey_path` is an input var: `ADMIN_SSH_PUBKEY_PATH` env var or
  `-e admin_ssh_pubkey_path=...` (default `~/Documents/certs/lightnode.pub`).
- Root SSH for Ansible: `ansible_user` + shared
  `ansible_ssh_private_key_file` default live in `group_vars/all/vars`;
  override per group (`[<slot>:vars]`) or per host in `hosts`. A machine
  serving several slots necessarily uses its single root key for all of
  them — per-slot keys only differ when slots are on separate machines.
- `provision/hosts` and `.vault_pass` are gitignored — keep them local.
