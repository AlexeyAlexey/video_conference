# Tasks

## 1. Provision role and playbook

- [x] 1.1 Create `provision/roles/stream_server/tasks/main.yml` rendering
  the env file (`root:stream_server 0640`) and systemd unit (`root:root
  0644`) and enabling `stream_server.service` with `daemon_reload` —
  verify `ansible-playbook -i hosts stream_server.yml --syntax-check`
  passes (playbook added in 1.4)
- [x] 1.2 Add `templates/stream_server_env.j2` emitting `MIX_ENV=prod`,
  `HOST={{ host }}`, `PORT={{ host_port }}`, `SSL_KEY_PATH`,
  `SSL_CERT_PATH`, `STREAM_ADMIN_URL={{ stream_admin_url }}` — verify the
  rendered file contains all six variables against a `--check` run or
  local template render
- [x] 1.3 Add `templates/stream_server.service.j2` mirroring
  `backend.service.j2` (User, HOME, ERL_CRASH_DUMP, EnvironmentFile,
  WorkingDirectory/ExecStart/ExecStop via `current`, Restart, journal,
  ProtectSystem/PrivateTmp/ReadWritePaths) minus `AmbientCapabilities`,
  plus `NoNewPrivileges=yes` — verify the unit file diff shows only the
  intended deviations from the backend unit
- [x] 1.4 Add `stream_admin_url: "https://{{ hostvars[groups['backend'][0]]['host'] }}"`
  to `group_vars/stream_server.yml`, create `provision/stream_server.yml`
  (`hosts: stream_server`, `become: true`, role `stream_server`), and
  import it in `site.yml` between `backend.yml` and `frontend.yml` —
  verify `ansible-playbook -i hosts site.yml --syntax-check` passes

## 2. Release pipeline

- [x] 2.1 Guard the migrate step in `scripts/switch_release.sh` so it runs
  `bin/migrate` only when the switched release ships an executable one —
  verify a `bash -n` pass and a dry run against a release dir without
  `bin/migrate` flips `current` and issues the restart
- [ ] 2.2 End-to-end release check: `gen_release.sh ../stream_server <dir>`
  → `push_release.sh stream_server <host> <dir>` → `switch_release.sh
  stream_server <host>` — verify `systemctl status stream_server` shows
  the service running as user `stream_server` and UDP+TCP 4433 bound

## 3. Cert hash refresh

- [ ] 3.1 Add `scripts/refresh_stream_cert_hash.sh <backend_host>
  <stream_host>:<port>` computing the hex SHA-256 of the DER form of
  `provision/certs/server.crt` and applying it over SSH as
  `backend@<backend_host>` via `bin/backend eval`
  (`StreamServers.edit_stream_server_cert_hash` on the record looked up by
  `host`) — verify a run updates the record and `sha256sum` of the DER cert
  matches the stored value

## 4. Documentation

- [x] 4.1 Update `README.md`: add `stream_server.yml` to the playbook list
  and run order, the release/deploy commands for the slot, the one-time
  admin-portal registration (record `host` = `<ip>:4433`, application
  assignment, initial cert hash), UDP/4433 reachability note, and the
  renewal procedure including the hash-refresh step and service restart —
  verify each documented command is copy-paste accurate
- [x] 4.2 Update `AGENTS.md`: replace the deferred cert-hash note with the
  implemented mechanism and note the stream_server env contract
  (`MIX_ENV=prod` quirk, `STREAM_ADMIN_URL`) — verify no stale "deferred"
  language remains
- [x] 4.3 Run `openspec validate stream-server-deployment --strict` and
  resolve any findings

## External prerequisites (not implemented in this repo)

- stream_server repo: configure `:stream_admin_req_opts` in
  `config/runtime.exs` so the public-key fetch verifies against the
  backend's self-signed media cert (recommended: `cacerts` pinning via
  `SSL_CERT_PATH`; `verify_none` acceptable interim) — required before
  client auth works end to end.

## Workflow follow-up

- Archive the change after the project's review requirements are satisfied.
- Verify the archived result.
