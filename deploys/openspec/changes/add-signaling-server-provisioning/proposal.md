# Proposal

## Why

The `signaling_server` slot already has its inventory group, deploy user,
FHS directories, and scoped sudoers rule from `provision.yml`, and the app
itself became deployable (release Dockerfile, TLS-terminated endpoint,
required env contract) in the signaling_server repo's `release-deployability`
change. What is missing is everything that turns the slot into a running
service: no env file, no systemd unit, no playbook, no cert delivery, and
no vaulted secret — so the WebSocket signaling server cannot be deployed.

## What Changes

- Add `host_port=4001` to the `signaling_server` inventory host — drives
  both `PORT` and `SIGNALING_SERVER_HOST`.
- Convert `group_vars/signaling_server.yml` into
  `group_vars/signaling_server/{vars,vault}` (the backend pattern): vars
  gains `app_extra_groups: [ssl-cert]`, `ssl_key_path`, `ssl_cert_path`,
  `database_dir`/`database_name`, `signaling_admin_url` (resolves the
  backend slot's `host`, mirroring `stream_admin_url`), and
  `secret_key_base: '{{ vault_secret_key_base }}'`; the new vault file
  holds `vault_secret_key_base`.
- Add `signaling_server` to `media_cert_hosts` in
  `roles/certs/defaults/main.yml` and to the `certs.yml` play hosts — the
  app terminates TLS in-app with the shared media cert (no nginx in
  front).
- Add `provision/roles/signaling_server/` — mirrors `roles/stream_server`
  plus the `sqlite3` install from `roles/backend` (ops access to the
  SQLite DB): renders `/etc/signaling_server/signaling_server.env`
  (`root:signaling_server 0640`) and
  `/etc/systemd/system/signaling_server.service`, enables the unit with
  `daemon_reload` (not started — first `switch_release.sh` brings it up).
- Render the env contract the release requires: `PHX_SERVER=true`,
  `PHX_HOST`, `PORT`, `DATABASE_PATH`, `SECRET_KEY_BASE`,
  `SIGNALING_ADMIN_URL`, `SIGNALING_SERVER_HOST` (`{{ host }}:{{ host_port }}`),
  `SSL_KEY_PATH`, `SSL_CERT_PATH`. No `MIX_ENV` — unlike stream_server,
  this app's runtime config does not fetch it.
- Add `provision/signaling_server.yml` (`hosts: signaling_server`) and
  import it in `site.yml` between `stream_server.yml` and `frontend.yml`.
- Document the deploy + registration + renewal procedure in `README.md`
  and `AGENTS.md`: one-time signaling-server registration in the backend's
  admin portal (`host` = `<ip>:4001`, byte-for-byte equal to
  `SIGNALING_SERVER_HOST`), TCP/4001 reachability, cert renewal now
  restarts `signaling_server`, and the browser self-signed-cert caveat
  for `wss://<ip>:4001` (cert exceptions are per host:port).

## Capabilities

### New Capabilities
- `signaling-server-serving`: the signaling_server service runs as its own
  user from a root-managed env file, terminates TLS on its configured
  port with the shared media certificate, auto-migrates its SQLite
  database, and is wired to the backend's signaling-server-admin endpoint
  for join-token public-key lookups.

### Modified Capabilities
- `certificate-management`: media cert distribution gains a
  TLS-terminating recipient, and the documented renewal procedure gains
  restarting `signaling_server` — its endpoint reads the cert/key at
  boot, so a rotated cert is not picked up without a restart.

## Impact

- **Code**: `provision/hosts`, `provision/group_vars/signaling_server/`
  (new directory; flat `signaling_server.yml` removed),
  `provision/roles/certs/defaults/main.yml`, `provision/certs.yml`,
  new `provision/roles/signaling_server/` (tasks + env template +
  service template), `provision/signaling_server.yml`,
  `provision/site.yml`, `README.md`, `AGENTS.md`.
- **Not changed**: `scripts/` — `gen_release.sh`, `push_release.sh`, and
  `switch_release.sh` are app-name-generic; the release ships no
  `bin/migrate` and the switch already tolerates that (SQLite
  auto-migrates on boot). `provision.yml` needs nothing — the users role
  is slot-driven and the slot's vars exist. The cert CSR needs nothing —
  SANs are built from every `host` in `groups['all']`.
- **Operations**: one-time manual registration in the backend's
  signaling-server admin portal before clients can be routed to this
  server; TCP/4001 must be reachable inbound (no firewall management in
  this project). Users' browsers must trust the deployment's self-signed
  cert for `<host>:4001` separately from `:443`/`:8443`.
- **Secrets**: a new `vault_secret_key_base` must be generated
  (`mix phx.gen.secret` in the app repo) and ansible-vault-encrypted into
  `group_vars/signaling_server/vault` before `signaling_server.yml` runs.
