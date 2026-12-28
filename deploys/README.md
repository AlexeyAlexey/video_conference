# Deploys

Ansible project + release scripts that deploy the videoconference stack onto
Ubuntu/Debian hosts using FHS paths and per-app users. Each app slot
(`backend`, `stream_server`, `signaling_server`, `frontend`) gets its own
deploy/runtime user; services no longer run as root. A fifth slot,
`ca_local`, is a file-based certificate authority — a user on one managed
host, no service.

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
  - `certs/` — control-node staging for CSRs and CA-signed certs
    (gitignored); private keys never leave their host
- `scripts/` — release lifecycle helpers (run from this directory)

## Prerequisites

- ansible-core plus the `community.crypto` and `ansible.posix` collections on
  the control node, and `python3-cryptography` there (`certs.yml` installs
  it on managed hosts itself)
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
ansible-playbook -i hosts certs.yml       # per-host keys/CSRs -> sign on ca_local -> distribute + trust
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

(`certs.yml` writes this hex SHA-256 of the media cert's DER encoding to
`provision/certs/media.sha256` every run.)

Client auth additionally requires the `stream_admin_req_opts` fix in the
stream_server repo (Req TLS verification against the backend endpoint —
which now chains to `ca_local` in the host's system trust store).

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

Clients connect to `wss://<signaling-ip>:4001` directly — like every other
endpoint it is covered by the one-time `ca_local.crt` import (see
[Certificates](#certificates)); no per-port exception is needed.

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

## Certificates

All TLS leaves are issued by a local root CA, `ca_local`, whose key lives
on the single `ca_local` inventory host under `/var/lib/ca_local/` (owned
by the `ca_local` user, mode `0600`) and never leaves that machine — the
control node holds no signing key. Each TLS-terminating host generates its
own EC (secp256r1) private key in place under `/etc/ssl/private/` — keys
are never transmitted or copied; only CSRs and signed certs transit the
control node (`provision/certs/csr/` and `provision/certs/issued/`).

Two leaf kinds: the 12-day **media cert** (`media.crt`/`media.key`,
`stream_server` only — WebTransport `serverCertificateHashes` pinning
needs ≤13 days) and **service leaves** (one `server.crt`/`server.key` per
`backend`, `signaling_server`, and `frontend` host, SAN covering only that
host). `certs.yml` also writes `provision/certs/media.sha256` — the hex
SHA-256 of the media cert's DER encoding, ready for the admin portal's
`cert_hash` field.

### Trusting the CA

Every managed host gets `ca_local.crt` under
`/usr/local/share/ca-certificates/` plus `update-ca-certificates`, so
service-to-service TLS (e.g. stream_server → backend) validates out of the
box. Each **user** imports the root once into their browser/OS trust store
— it covers the frontend (`:8443`), the signaling endpoint (`:4001`), and
any future endpoint, replacing per `host:port` exceptions. Until they do,
requests fail with `ERR_CERT_AUTHORITY_INVALID`.

The public root cert to import:

```bash
cat provision/certs/issued/ca_local.crt
```

The frontend also serves it at `https://<host>:8443/ca_local.crt`
(`application/x-x509-ca-cert`) so a user can fetch it straight onto the
device — on an untrusted device the browser shows the cert warning once;
proceed (Advanced → Proceed), download, and install.

Per-device steps:

- **Android (Chrome/Opera)**: open `https://<host>:8443/ca_local.crt` and
  proceed once past the warning to download it — modern Android refuses
  browser-side CA installs ("must be installed in Settings"), so finish
  via Settings → Security → Encryption & credentials → Install a
  certificate → CA certificate → Install anyway → pick `ca_local.crt`
  from Downloads. Chrome and Opera trust user-installed CAs; the import
  covers `:8443` and the signaling `wss://<host>:4001`. Firefox mobile
  has no CA import — use Chrome/Opera or desktop Firefox's own store.

- **Chrome/Edge**: Settings → Privacy & security → Security → Manage
  certificates → Authorities → Import, check "Trust this certificate for
  identifying websites".
- **Firefox**: Settings → Privacy & Security → Certificates → View
  Certificates → Authorities → Import, check "Trust this CA to identify
  websites". (Firefox keeps its own trust store — importing into the OS
  store does not cover it.)
- **OS trust store** (covers curl, desktop apps, most Chromium-based
  browsers on Linux): copy `ca_local.crt` to
  `/usr/local/share/ca-certificates/` and run
  `sudo update-ca-certificates`.

After a CA renewal, repeat this import once — leaf renewals never require
it.

### Media cert (~every 12 days)

```bash
ansible-playbook -i hosts certs.yml      # from provision/
```

The media leaf re-issues on every run, so update the stream server's
`cert_hash` record right after — WebTransport clients pin
`serverCertificateHashes` served from the backend's admin data, so a
stale hash rejects every client after rotation. In the stream server
admin portal (`https://<backend-ip>/stream-server-admin/stream-servers`)
set `cert_hash` to the new media cert hash:

```bash
cat provision/certs/media.sha256
```

Update the record before restarting the service so the bad-creds window is
just the restart latency, then `systemctl restart stream_server` as
the `stream_server` user. No other service is touched — service leaves
are unchanged by routine media rotations.

### Service leaves (~yearly)

Each service leaf's validity is pinned by `service_cert_not_before` /
`service_cert_not_after` — absolute ASN.1 times in
`provision/roles/certs/defaults/main.yml` — so routine `certs.yml` runs
leave them alone. To renew, bump `service_cert_not_after` ~1 year out,
then re-issue and re-distribute:

```bash
ansible-playbook -i hosts certs.yml      # from provision/
```

The Elixir services need no restart: Erlang's `:ssl` PEM cache re-reads
`SSL_CERT_PATH`/`SSL_KEY_PATH` when the files change, so `backend` and
`signaling_server` serve the new leaf on the next handshake (verified —
both switched mid-run without a restart). nginx, however, must be told:
`ssh root@<host> systemctl reload nginx` — the `frontend` user has no
polkit rule, and a cert change alone doesn't trigger the role's reload
handler. No `cert_hash` update is needed. There is no automatic renewal —
the certs expire silently if the date isn't bumped.

### CA (~10 years)

The root's validity is pinned by `ca_not_before` / `ca_not_after` in the
same defaults file. To extend it, bump `ca_not_after` and re-run
`certs.yml` — the new root re-distributes to every host's trust store
automatically and existing leaves keep working (same CA key). To rotate
the CA *key*, delete `/var/lib/ca_local/ca_local.key` and
`ca_local.crt` on the CA host and re-run — a fresh root is bootstrapped
and every leaf re-issues under it. Either way users must re-import
`ca_local.crt` once, and the media `cert_hash` needs its usual refresh.

Migration note: the first `certs.yml` run after introducing the CA
bootstraps `ca_local`, re-issues every leaf under it, and installs the
root into every host's trust store. Afterwards: reload nginx (it keeps
serving the old cert until told — `ssh root@<host> systemctl reload
nginx`; `backend`/`signaling_server` pick the new leaf up on their own),
refresh `cert_hash` + restart `stream_server`, and have each user import
`ca_local.crt` once — until they do, browsers hit
`ERR_CERT_AUTHORITY_INVALID` instead of the old per-port exceptions, which
can then be removed.

## Adding another app

1. Add the host to `provision/hosts` under a group named for the slot
   (`ansible_host`, `host`, `ansible_user=root`).
2. Create `provision/group_vars/<slot>.yml` with `app_name`/`app_service` (plus
   overrides: `app_extra_groups`, `app_home`, `app_directories`).
3. If it terminates TLS, add the slot to `service_cert_hosts` in
   `roles/certs/defaults/main.yml` (or `media_cert_hosts` for a
   WebTransport media endpoint) and to the first `certs.yml` play's hosts —
   it then gets its own key + CA-signed leaf.
4. Write `roles/<slot>/` rendering `/etc/<slot>/<slot>.env` and
   `/etc/systemd/system/<slot>.service`.
5. Add `<slot>.yml` and import it in `site.yml`.
6. Run `provision.yml`, then `certs.yml`, then `<slot>.yml`.

## Multi-host

Each slot group maps to its own `ansible_host`; nothing assumes a shared
filesystem — each host generates its own key/CSR, CSRs route through the
control node to the `ca_local` host for signing, and signed leaves are
pushed back per host.
