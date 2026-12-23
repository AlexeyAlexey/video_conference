# Tasks

## 1. Inventory and group vars

- [x] 1.1 Add `host_port=4001` to the `signaling_server` host in
  `provision/hosts` — verify `ansible-inventory -i hosts --host
  signaling_server` shows `host_port: 4001`
- [x] 1.2 Convert `provision/group_vars/signaling_server.yml` into
  `provision/group_vars/signaling_server/vars` (existing `app_name`/
  `app_service` preserved) adding `app_extra_groups: [ssl-cert]`,
  `ssl_key_path`, `ssl_cert_path`, `database_dir: /var/lib/signaling_server`,
  `database_name`, `signaling_admin_url: "https://{{ hostvars[groups['backend'][0]]['host'] }}"`,
  and `secret_key_base: '{{ vault_secret_key_base }}'` — verify
  `ansible-inventory -i hosts --host signaling_server` resolves all vars
- [x] 1.3 Create `provision/group_vars/signaling_server/vault` with
  `vault_secret_key_base` (generate via `mix phx.gen.secret` in the app
  repo) encrypted with `ansible-vault` — verify
  `ANSIBLE_VAULT_PASSWORD_FILE` is set and `ansible-vault view` round-trips
  the value

## 2. Cert delivery

- [x] 2.1 Add `signaling_server` to `media_cert_hosts` in
  `provision/roles/certs/defaults/main.yml` and to the `hosts:` line in
  `provision/certs.yml` — verify `ansible-playbook -i hosts certs.yml
  --syntax-check` passes and a `--check` run shows the cert/key copy tasks
  targeting the signaling_server host

## 3. Role and playbook

- [x] 3.1 Create `provision/roles/signaling_server/tasks/main.yml`:
  install `sqlite3`, render the env file (`root:signaling_server 0640`),
  render the systemd unit (`root:root 0644`), enable
  `signaling_server.service` with `daemon_reload` — verify
  `ansible-playbook -i hosts signaling_server.yml --syntax-check` passes
  (playbook added in 3.4)
- [x] 3.2 Add `templates/signaling_server_env.j2` emitting `PHX_SERVER=true`,
  `PHX_HOST={{ host }}`, `PORT={{ host_port }}`,
  `DATABASE_PATH={{ database_dir }}/{{ database_name }}`,
  `SECRET_KEY_BASE={{ secret_key_base }}`,
  `SIGNALING_ADMIN_URL={{ signaling_admin_url }}`,
  `SIGNALING_SERVER_HOST={{ host }}:{{ host_port }}`, `SSL_KEY_PATH`,
  `SSL_CERT_PATH` — verify the rendered file contains all nine variables
  against a `--check` run or local template render
- [x] 3.3 Add `templates/signaling_server.service.j2` mirroring
  `stream_server.service.j2` (User, HOME, ERL_CRASH_DUMP, EnvironmentFile,
  WorkingDirectory/ExecStart/ExecStop via `current`, Restart, journal,
  `NoNewPrivileges`, ProtectSystem/PrivateTmp/ReadWritePaths) with paths
  renamed to `signaling_server` — verify the unit file diff shows only the
  intended name/path deviations
- [x] 3.4 Create `provision/signaling_server.yml` (`hosts:
  signaling_server`, `become: true`, role `signaling_server`) and import it
  in `site.yml` between `stream_server.yml` and `frontend.yml` — verify
  `ansible-playbook -i hosts site.yml --syntax-check` passes

## 4. Documentation

- [x] 4.1 Update `README.md`: add `signaling_server.yml` to the playbook
  list and run order, the release/deploy commands for the slot, the
  one-time admin-portal registration (record `host` = `<ip>:4001`
  matching `SIGNALING_SERVER_HOST` byte-for-byte, application
  assignment), TCP/4001 reachability note, the `wss://<ip>:4001`
  self-signed-cert caveat (browser cert exceptions are per host:port),
  and the renewal procedure now including the `signaling_server` restart —
  verify each documented command is copy-paste accurate
- [x] 4.2 Update `AGENTS.md`: roles table gains `signaling_server`,
  conventions note the flat→directory group_vars layout and the env
  contract (no `MIX_ENV`, `SIGNALING_SERVER_HOST` byte-for-byte
  coupling), gotchas note the renewal restart and the `:4001` cert
  exception — verify no stale "no env/unit role yet" language remains
- [x] 4.3 Run `openspec validate add-signaling-server-provisioning
  --strict` and resolve any findings

## 5. End-to-end

- [ ] 5.1 Provision flow: `provision.yml` → `certs.yml` →
  `signaling_server.yml` against the host — verify
  `/etc/signaling_server/signaling_server.env` is `root:signaling_server
  0640` with all vars, `/etc/ssl/private/server.key` is readable by the
  `signaling_server` user, and the unit is enabled but not yet running
- [ ] 5.2 Release flow: `gen_release.sh ../signaling_server <dir>` →
  `push_release.sh signaling_server <host> <dir>` → `switch_release.sh
  signaling_server <host>` — verify `systemctl status signaling_server`
  shows the service running as user `signaling_server`, TCP 4001 serving
  HTTPS with the media cert (`openssl s_client -connect <host>:4001`),
  and the SQLite DB migrated under `/var/lib/signaling_server/`
- [ ] 5.3 Register the server in the backend's signaling-server admin
  portal (`host` = `<ip>:4001`, assign to the application) — verify a
  join token's `host` claim matches `SIGNALING_SERVER_HOST` and a
  `wss://<ip>:4001/socket` connection can be authorized

## External prerequisites (not implemented in this repo)

- signaling_server repo: the `release-deployability` change
  (Dockerfile.deb12, TLS endpoint, env contract) must be merged — it is
  the release this deploy serves.

## Workflow follow-up

- Archive the change after the project's review requirements are satisfied.
- Verify the archived result.
