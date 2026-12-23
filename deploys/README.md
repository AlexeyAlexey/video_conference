# Deploys

Ansible project + release scripts that deploy the videoconference stack onto
Ubuntu/Debian hosts using FHS paths and per-app users. Each app slot
(`backend`, `stream_server`, `signaling_server`, `frontend`) gets its own
deploy/runtime user; services no longer run as root.

## Layout

- `provision/` — the Ansible project (run all `ansible-playbook` commands
  from inside it):
  - `hosts` — inventory, one host per app slot group
  - `group_vars/<slot>/` — per-slot config incl. vault secrets via the
    `vars`/`vault` indirection; `group_vars/all/vars` holds only the shared
    `admin_ssh_pubkey_path`
  - `provision.yml`, `certs.yml`, `backend.yml`, `stream_server.yml`,
    `signaling_server.yml`, `frontend.yml`, `site.yml` — playbooks
  - `roles/users`, `roles/certs`, `roles/backend`, `roles/stream_server`,
    `roles/signaling_server`, `roles/frontend` — roles
  - `certs/` — TLS material generated on the control node (gitignored)
- `scripts/` — release lifecycle helpers (run from this directory)

## Prerequisites

- ansible-core plus the `community.crypto` and `ansible.posix` collections on
  the control node, and `python3-cryptography`
- root SSH access to each target host (`ansible_user=root` in
  `provision/hosts`)
- `ANSIBLE_VAULT_PASSWORD_FILE` pointing at the vault password file
- Docker on the control node (release builds)
- the deploy admin pubkey at `admin_ssh_pubkey_path` — an input var resolved
  from the `ADMIN_SSH_PUBKEY_PATH` env var (or `-e admin_ssh_pubkey_path=...`),
  default `~/Documents/certs/lightnode.pub`

## Provision and configure

Order matters — provisioning creates the users and dirs that certs and the
backend role rely on, and certs must run before backend so the TLS cert
paths in the env files resolve. All ansible commands run from `provision/`:

```bash
cd provision
ansible-playbook -i hosts provision.yml   # app users, FHS dirs, polkit rules
ansible-playbook -i hosts certs.yml       # generate on control node, distribute
ansible-playbook -i hosts backend.yml     # /etc/backend/backend.env + backend.service
ansible-playbook -i hosts stream_server.yml  # env + stream_server.service (UDP+TCP 4433)
ansible-playbook -i hosts signaling_server.yml  # env + signaling_server.service (TCP 4001)
ansible-playbook -i hosts frontend.yml    # nginx + /etc/nginx site for the SPA
```

or run everything at once:

```bash
ansible-playbook -i hosts site.yml        # from provision/
```

## Deploy a release

```bash
scripts/gen_release.sh ../backend /tmp/backend/releases        # run from deploys/
scripts/push_release.sh backend <host-ip> /tmp/backend/releases <timestamp>
scripts/switch_release.sh backend <host-ip> <timestamp>
```

`<timestamp>` is optional on push and switch — omit it to use the newest
release (the newest timestamped dir locally for push, the newest under
`<release-root>/releases/` on the host for switch). Use a separate local
releases dir per app (`/tmp/<app>/releases`) — the newest-dir lookup would
otherwise pick up a different app's release.

`push_release.sh`/`switch_release.sh` authenticate as `backend@<host>` with the
admin key — no root SSH. The switch flips `/opt/backend/current`, runs
`bin/migrate` with `/etc/backend/backend.env` loaded, then
`systemctl restart backend` — authorized by the app user's scoped polkit
rule (`/etc/polkit-1/rules.d/50-deploy-backend.rules`), so no `sudo` is
involved; `sudo systemctl` as an app user no longer works. Rollback:
re-run `switch_release.sh` with an older timestamp.

The same trio works for `stream_server` (authenticate as
`stream_server@<host>`):

```bash
scripts/gen_release.sh ../stream_server /tmp/stream_server/releases
scripts/push_release.sh stream_server <host-ip> /tmp/stream_server/releases <timestamp>
scripts/switch_release.sh stream_server <host-ip> <timestamp>
```

Its release ships no `bin/migrate`, so the switch only flips
`/opt/stream_server/current` and restarts `stream_server.service`. The
service binds `HOST:PORT` (`<public-ip>:4433`) on UDP+TCP — make sure the
host/cloud firewall allows inbound UDP 4433; this project manages no
firewall rules.

One-time registration before the service can serve clients: in the
backend's stream server admin portal
(`https://<backend-ip>/stream-server-admin/stream-servers`) create the
stream server with `host` = `<stream-ip>:4433`, assign the application to
it, and set `cert_hash` to the current media cert hash:

```bash
cat provision/certs/media.sha256
```

(`certs.yml` writes this hex SHA-256 of the media cert's DER encoding next to
`media.crt` every run.)

Client auth additionally requires the `stream_admin_req_opts` fix in the
stream_server repo (Req TLS verification against the backend's
self-signed endpoint — pin the service cert as CA).

The same trio works for `signaling_server` (authenticate as
`signaling_server@<host>`):

```bash
scripts/gen_release.sh ../signaling_server /tmp/signaling_server/releases
scripts/push_release.sh signaling_server <host-ip> /tmp/signaling_server/releases <timestamp>
scripts/switch_release.sh signaling_server <host-ip> <timestamp>
```

Its release ships no `bin/migrate` either — the app auto-migrates its
SQLite DB under `/var/lib/signaling_server/` on boot, so the switch only
flips `/opt/signaling_server/current` and restarts
`signaling_server.service`. The endpoint terminates TLS in-app on TCP
`<host-ip>:4001` (`PORT`/`SIGNALING_SERVER_HOST` both render from
`host_port` in `provision/hosts`) — make sure the host/cloud firewall
allows inbound TCP 4001; this project manages no firewall rules.

One-time registration before the service can serve clients: in the
backend's signaling server admin portal create the server with `host` =
`<signaling-ip>:4001` — byte-for-byte equal to the env file's
`SIGNALING_SERVER_HOST`, including the `:4001` suffix (join tokens' `host`
claim is checked against it) — and assign the application to it. Unlike
stream_server there is no `cert_hash` to set.

Browser caveat: clients connect to `wss://<signaling-ip>:4001` directly
and the service cert is self-signed, so users must accept the certificate
for `<signaling-ip>:4001` separately — cert exceptions are scoped per
host:port, so accepting it on `:8443` does not cover `:4001` (visiting
`https://<signaling-ip>:4001` once and accepting the warning is enough).

The `frontend` slot is a static site with its own script trio
(`*_frontend.sh` — same pipeline, no `<app>` arg). `gen_release_frontend.sh`
needs the `VITE_*` build vars exported first — all of them point at the
frontend's own public origin because nginx serves the site and proxies the
API/websocket paths on one origin:

```bash
export VITE_SCHEMA=https VITE_HOST=<host-ip> VITE_PORT=8443
export VITE_MANAGER_WEBSOCKET_SERVER_PROTOCOL=wss
export VITE_MANAGER_HTTP_SERVER_PROTOCOL=https
export VITE_MANAGER_SERVER_HOST=<host-ip>
export VITE_MANAGER_SERVER_PORT=8443
export VITE_MANAGER_HTTP_SERVER_PORT=8443

scripts/gen_release_frontend.sh ../frontend /tmp/frontend/releases
scripts/push_release_frontend.sh <host-ip> /tmp/frontend/releases <timestamp>
scripts/switch_release_frontend.sh <host-ip> <timestamp>
```

`gen_release_frontend.sh` forwards every exported `VITE_*` var as a Docker
build arg — change any value and the bundle must be rebuilt. The switch only
flips `/var/www/frontend/current` (releases under
`/var/www/frontend/releases/`); there is no env file, no migrate, and no
restart — nginx resolves `current` per request, and the `frontend` user has
no polkit rule.

## Cert renewal

Two certs, two cadences: the 12-day **media cert**
(`media.crt`/`media.key`, `stream_server` only — WebTransport
`serverCertificateHashes` pinning needs ≤13 days) and the long-lived
**service cert** (`server.crt`/`server.key`, shared by `backend`,
`signaling_server`, and the frontend nginx). `certs.yml` also writes
`provision/certs/media.sha256` — the hex SHA-256 of `media.crt`'s DER
encoding, ready for the admin portal's `cert_hash` field.

### Media cert (~every 12 days)

```bash
ansible-playbook -i hosts certs.yml      # from provision/
```

Then update the stream server's `cert_hash` record — WebTransport clients
pin `serverCertificateHashes` served from the backend's admin data, so a
stale hash rejects every client after rotation. In the stream server
admin portal (`https://<backend-ip>/stream-server-admin/stream-servers`)
set `cert_hash` to the new media cert hash:

```bash
cat provision/certs/media.sha256
```

Update the record before restarting the service so the bad-creds window is
just the restart latency, then `systemctl restart stream_server` as
the `stream_server` user. No other service is touched — the service cert
is unchanged by routine media rotations.

### Service cert (~yearly)

The service cert's validity is pinned by `service_cert_not_after` — an
absolute ASN.1 time in `provision/roles/certs/defaults/main.yml` — so
routine `certs.yml` runs leave it alone. To renew, bump that date ~1 year
out, then re-distribute:

```bash
ansible-playbook -i hosts certs.yml      # from provision/
```

Restart `backend` and `signaling_server` as their app users (each reads
the cert/key at boot) and reload nginx on the frontend host
(`ssh root@<host> systemctl reload nginx` — the `frontend` user has no
polkit rule, and a cert change alone doesn't trigger the role's reload
handler). No `cert_hash` update is needed. There is no automatic renewal —
the cert expires silently if the date isn't bumped.

Migration note: the first `certs.yml` run after the media/service split
regenerates both certs — expect one browser re-prompt on `:8443`/`:4001`
and one `cert_hash` refresh. After that, only the media cert rotates on
the 12-day schedule.

## Adding another app

1. Add the host to `provision/hosts` under a group named for the slot
   (`ansible_host`, `host`, `ansible_user=root`).
2. Create `provision/group_vars/<slot>.yml` with `app_name`/`app_service` (plus
   overrides: `app_extra_groups`, `app_home`, `app_directories`).
3. If it terminates TLS, add the slot to `service_cert_hosts` in
   `roles/certs/defaults/main.yml` (or `media_cert_hosts` for a
   WebTransport media endpoint) and to the `certs.yml` play hosts.
4. Write `roles/<slot>/` rendering `/etc/<slot>/<slot>.env` and
   `/etc/systemd/system/<slot>.service`.
5. Add `<slot>.yml` and import it in `site.yml`.
6. Run `provision.yml`, then `certs.yml`, then `<slot>.yml`.

## Multi-host

Each slot group maps to its own `ansible_host`; nothing assumes a shared
filesystem — certs are generated once on the control node and copied per host.
