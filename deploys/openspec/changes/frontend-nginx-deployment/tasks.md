# Tasks

## 1. Frontend release build (frontend repo)

- [x] 1.1 Add `Dockerfile.deb12` in `../frontend`: node base, `npm i -g
  npm@11.6.2 && npm ci`, `ARG`/`ENV` passthrough for all `VITE_*` vars,
  `npm run build`, `dist/` copied to `/app`; verify
  `docker build -f Dockerfile.deb12 -t frontend .` succeeds and
  `docker cp <c>:/app` yields the built site (`app/index.html`,
  `app/assets/`)

## 2. Provisioning updates (deploys repo)

- [x] 2.1 Make the `users` role sudoers task conditional: render
  `deploy-sudoers.j2` only when `app_service` is defined, and remove
  `/etc/sudoers.d/deploy-<app>` (state: absent) when it is not; verify
  `ansible-playbook -i hosts provision.yml --syntax-check` passes
- [x] 2.2 Rewrite `group_vars/frontend.yml`: drop `app_service`,
  `listen_port`, `site_root`, `server_name`, `ssl_certificate*`; set
  `app_directories` to `/var/www/frontend` and
  `/var/www/frontend/releases` (`frontend:www-data 0750`), add
  `frontend_listen_port: 8443`; verify the file parses and
  `ansible-inventory -i hosts --host frontend` shows the new vars
- [x] 2.3 Add `frontend` to `media_cert_hosts` in
  `roles/certs/defaults/main.yml` and to `certs.yml` play hosts
  (`hosts: backend,stream_server,frontend`); verify
  `ansible-playbook -i hosts certs.yml --syntax-check` passes

## 3. Frontend role and playbook

- [x] 3.1 Create `roles/frontend`: install `nginx` via apt, render
  `frontend-site.j2` to `/etc/nginx/sites-available/frontend`
  (TLS `server.crt`/`server.key`, `root /var/www/frontend/current/app`,
  proxy block for `/phones|phone_book|shared_link|conference|socket|live`
  to `https://<backend host>:<host_port>` via
  `hostvars[groups['backend'][0]]`, SPA fallback, `/assets/` cache), remove
  `sites-enabled/default`, enable+start nginx; verify
  `ansible-playbook -i hosts frontend.yml --syntax-check` passes
- [x] 3.2 Create `frontend.yml` (`hosts: frontend`, role `frontend`) and
  import it in `site.yml` after `backend.yml`; verify
  `ansible-playbook -i hosts site.yml --syntax-check` passes

## 4. Release scripts

- [x] 4.1 `gen_release_frontend.sh`: forward every `VITE_*` env var as a
  `--build-arg`; verify `VITE_HOST=example VITE_PORT=8443
  scripts/gen_release_frontend.sh ../frontend /tmp/releases` produces
  `/tmp/releases/<ts>/app.tar.gz` and the bundle contains the passed host
- [x] 4.2 Add `push_release_frontend.sh` + `switch_release_frontend.sh`
  (release root `/var/www/frontend`, no `<app>` arg);
  `switch_release_frontend.sh` is the symlink flip only (no env source,
  no `bin/migrate`, no `systemctl`); verify with `bash -n` plus a dry
  review that the backend scripts are unchanged from HEAD
- [x] 4.3 Update README + AGENTS.md: frontend deploy commands, required
  `VITE_*` exports, cert-renewal now includes an nginx reload, remove
  `frontend` from "no env/unit roles yet"; verify docs match the scripts

## 5. End-to-end verification on the host

- [ ] 5.1 Run `provision.yml`, `certs.yml`, `frontend.yml` against the
  frontend host; verify `/etc/sudoers.d/deploy-frontend` is absent,
  `/etc/ssl/certs/server.crt` present, nginx active on `:8443`, and
  `sites-enabled/default` gone
- [ ] 5.2 Full release cycle: `VITE_HOST=<host> VITE_PORT=8443
  VITE_SCHEMA=https VITE_MANAGER_*=…` → `gen_release_frontend.sh` →
  `push_release_frontend.sh` → `switch_release_frontend.sh`; verify
  `curl -k https://<host>:8443/` returns `index.html`, a `/socket`
  upgrade reaches the backend, and an unknown path falls back to
  `index.html`
- [ ] 5.3 Rollback check: `switch_release_frontend.sh` with the previous
  timestamp; verify `current` repoints and content reverts
