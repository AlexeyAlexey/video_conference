# Tasks

## 1. Slot config relocation

- [x] 1.1 Move `group_vars/backend/` → `slots/backend/`, `group_vars/signaling_server/` → `slots/signaling_server/`, `group_vars/stream_server.yml` → `slots/stream_server.yml`, `group_vars/frontend.yml` → `slots/frontend.yml`, `group_vars/ca_local.yml` → `slots/ca_local.yml` (preserving vars/vault dirs); fold each slot's `host_port` value into its slot file; verify `rg 'host_port' provision/hosts` returns nothing once the inventory is rewritten in task 4.1
- [x] 1.2 Add `ansible_ssh_private_key_file` shared default to `group_vars/all/vars`; verify `ansible-inventory -i provision/hosts --list` resolves the var on every host
- [x] 1.3 Delete the emptied `group_vars/<slot>` files/dirs; verify `find provision/group_vars -type f` lists only `all/vars`

## 2. Per-slot playbooks

- [x] 2.1 Rewrite `provision.yml` as one users-play per slot (`hosts: <slot>` + `vars_files: slots/<slot>` + `roles: [users]`, including ca_local); verify `ansible-playbook -i hosts provision.yml --syntax-check` passes and `--limit backend` plans only the backend play
- [x] 2.2 Update `backend.yml`, `stream_server.yml`, `signaling_server.yml`, `frontend.yml` to `hosts: <slot>` + `vars_files: slots/<slot>` + `roles: [users, <slot>]`; verify `--syntax-check` passes on all four and `ansible-playbook backend.yml --list-tasks` shows users tasks before backend tasks

## 3. Certs role — per-slot shared leaves

- [x] 3.1 Rework `roles/certs/defaults/main.yml`: replace `cert_kinds`/`media_cert_hosts`/`service_cert_hosts` machinery with a slot→leaf mapping where each host's needed leaves derive from `group_names` ∩ TLS slots, and per-slot machine lists (for stale removal) map groups → `ansible_host`; verify a host in both `backend` and `stream_server` groups needs `backend` + `stream_server` leaves
- [x] 3.2 Extend `roles/certs/tasks/sign.yml` (or a new leaf task file) to generate each TLS slot's key+CSR on the `ca_local` host as `ca_local` under `/var/lib/ca_local/leaves/<slot>/` (`0600`), SAN = `localhost` + `127.0.0.1` + every `host` in the slot's group; verify two hosts in `[stream_server]` produce one CSR whose SAN lists both hosts
- [x] 3.3 Update signing to issue per-slot leaves (media properties keyed on the `stream_server` slot: `+12d`, forced re-issue, `media.sha256` artifact) and fetch issued `<slot>.key`+`<slot>.crt` to the control node's certs dir; verify `media.sha256` matches the issued stream_server leaf
- [x] 3.4 Replace the per-host generate phase: `certs.yml` becomes sign (ca_local) + distribute (`hosts: all`); update `distribute.yml` to copy each slot's `<slot>.key`/`.crt` to every host in its group and remove stale material (old `server.*`/`media.*` names + leaves for unserved slots); verify the playbook is idempotent and a shared host receives both its slots' leaves
- [x] 3.5 Update `ssl_key_path`/`ssl_cert_path` in `slots/<slot>` files to the `<slot>.key`/`.crt` names; verify rendered env templates reference the new paths

## 4. Inventory

- [x] 4.1 Rewrite `provision/hosts` with real host names per group (removing group-name == host-name warnings and `host_port` host vars), documenting the `[all:vars]`/`[<slot>:vars]` ssh key override pattern in comments; verify `ansible -i hosts all --list-hosts` shows no same-name warnings and each slot group's membership is correct

## 5. Docs

- [x] 5.1 Update `README.md`: per-app deploy commands, co-location instructions (same `ansible_host` in multiple groups), shared-leaf cert model (one cert per slot, SAN covers all its hosts, key custody on CA host + control-node transit), `cert_hash` renewal step for all stream records from the single `media.sha256`, single-backend limitation note; verify every documented command matches an actual playbook/script
- [x] 5.2 Update `AGENTS.md`: slot-file convention replaces group-vars convention, `host_port` ownership, ssh-key override caveat, per-slot leaf gotchas (`<slot>.crt` naming, SAN re-issue on membership change); verify no stale references to `group_vars/<slot>` or per-host leaf generation remain (`rg 'group_vars/' AGENTS.md` shows only `all`)

## 6. End-to-end verification

- [x] 6.1 Run `ansible-playbook -i hosts provision.yml` against the existing host; verify it reports no unexpected changes (idempotent) and `getent passwd` on the host lists only the assigned slots' users
- [x] 6.2 Run `certs.yml` then one `<app>.yml` against the existing host; verify playbook recap has zero failures and the app service still restarts via the app user
- [x] 6.3 Exercise a two-slot shared-host case (add a second slot group to the existing host in a scratch inventory or `--limit` combination); verify both slot users exist and the host receives both slots' shared leaves

## Workflow follow-up

- Archive `ca-local-certs` (complete, un-archived) **before** this change — this delta MODIFIES "Per-host key and CSR generation", which only exists in the main spec once `ca-local-certs` merges.
- Archive this change after the project's review requirements are satisfied.
