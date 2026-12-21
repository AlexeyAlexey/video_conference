# Tasks

## 1. Scaffold `deploys/` and migrate the Ansible project

- [x] 1.1 Create `deploys/` at the monorepo root and move `ansible/videoconference/` content into it (`hosts`, `ansible.cfg`, `site.yml`, `group_vars/`, `openspec/`, `.devin/`); verify `openspec list --json` still resolves a root inside `deploys/`
- [x] 1.2 Rename inventory groups to slot names — `[backend]`, `[stream_server]`, `[signaling_server]`, `[frontend]` — one host per group with its own `ansible_host`, `host`, `ansible_user=root`; verify `ansible all -i deploys/hosts --list-hosts` shows all four groups
- [x] 1.3 Delete obsolete roles (`videoconference`, `stream_server`, `videoconference_frontend`, old `certs`) and the old per-app `deploys/` script dirs; verify `git status` shows a clean move with no leftovers

## 2. `users` role and `provision.yml`

- [x] 2.1 Write `users` role: create per-slot user (key-only, no password), add `backend`/`stream_server` to `ssl-cert`, install `admin_pubkey_path` key into `authorized_keys`; verify against a test host that `ssh <app>@host true` works
- [x] 2.2 Extend `users` role: create `/opt/<app>/releases`, `/etc/<app>` (`root:<app> 0750`), `/var/lib/<app>` (`<app>:<app> 0750`), and `/var/www/frontend` for the frontend slot; verify `ansible --check` is idempotent on re-run
- [x] 2.3 Extend `users` role: render `/etc/sudoers.d/deploy-<app>` allowing only `systemctl start|stop|restart|status <service>` NOPASSWD, `validate: 'visudo -cf %s'`; verify `sudo -l -U <app>` shows only that rule
- [x] 2.4 Write `provision.yml` applying `users` to all hosts with per-slot user lists; verify a run creates all four users on their hosts

## 3. `certs` role — control-node generation and distribution

- [x] 3.1 Rewrite `certs` role: generate the 12-day EC media cert + key and JWT keypair under `deploys/certs/` via `delegate_to: localhost`; verify files exist locally and rerun is idempotent
- [x] 3.2 Add distribution tasks: push media cert+key to `backend` and `stream_server` hosts (`/etc/ssl/certs`, `/etc/ssl/private` `root:ssl-cert 0640`), JWT private key to `backend` only; verify remote file paths and permissions

## 4. `backend` role — env, unit, playbook

- [x] 4.1 Write `backend` role tasks: cert-hash fact from the distributed media cert, `/etc/backend/backend.env` template (`root:backend 0640`) with the full `runtime.exs` var set (`PHX_SERVER`, `PHX_HOST`, `PORT`, `JWT_SECRET`, `SECRET_KEY_BASE`, `SECRET_KEY_TO_ENCRYPT_PRIVATE_KEY`, `TELEPHONE_SWITCHBOARD_PRIVET_KEY`, `HTTP3_SERVER_*`, `SIGNALING_SERVER_SOCKET_SCHEME`, `DATABASE_PATH` + both admin DB paths under `/var/lib/backend/`); verify rendered file content
- [x] 4.2 Write `backend.service.j2`: `User=backend`, `EnvironmentFile=/etc/backend/backend.env`, `WorkingDirectory=/opt/backend/current/app`, `ExecStart=.../bin/backend start`, `AmbientCapabilities=CAP_NET_BIND_SERVICE`, `Environment=HOME=/var/lib/backend`; verify `systemd-analyze verify` passes on the rendered unit
- [x] 4.3 Add `vault_secret_key_to_encrypt_private_key` to `group_vars/all/vault` and the indirection in `vars`; write `backend.yml` + update `site.yml` (provision → certs → backend); verify `ansible-vault view` and a `--check` run pass

## 5. Backend release rename

- [x] 5.1 Add `releases: [backend: [...]]` to `backend/mix.exs` and update `rel/overlays/bin/{server,migrate}` (plus `.bat` files) to invoke `./backend`; verify `MIX_ENV=prod mix release` produces `_build/prod/rel/backend/bin/backend`
- [x] 5.2 Update `Dockerfile` and `Dockerfile.deb12` (`COPY --from=builder .../rel/backend` and `CMD ["bin/backend", "start"]`); verify the deb12 image builds and the container starts

## 6. Deploy scripts

- [x] 6.1 Write `deploys/scripts/gen_release.sh` (docker build via `Dockerfile.deb12` → `app.tar.gz`); verify it produces a timestamped tarball locally
- [x] 6.2 Write `push_release.sh` and `switch_release.sh` operating as `<app>@<host>` against `/opt/<app>/releases/` + `current`, running `bin/migrate` and `sudo systemctl restart backend`; verify a full push→switch cycle on the backend host

## 7. README and AGENTS

- [x] 7.1 Write `deploys/README.md`: prerequisites, playbook order (`provision.yml` → `certs.yml` → `backend.yml`), release flow, 12-day cert renewal procedure, manual cleanup of legacy `/home/*` paths, and the add-an-app recipe; verify every documented command is accurate
- [x] 7.2 Update `AGENTS.md` for the new layout and record the deferred cert-hash redesign note (backend needs SHA-256 of stream_server's cert; revisit in the stream_server deploy change); verify no stale `/home/*` references remain
