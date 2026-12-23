# Tasks

## 1. Users role — polkit authorization

- [x] 1.1 Create `roles/users/templates/deploy-polkit.rules.j2` — a `polkit.addRule` JS rule granting `manage-units` when `subject.user == "{{ app_name }}"`, `action.lookup("unit") == "{{ app_service }}.service"`, and the verb is in `start, stop, restart, try-restart, reload, reload-or-restart, try-reload-or-restart, reset-failed`, falling through with `polkit.Result.NOT_HANDLED`. Verify by rendering mentally or on-host that `backend` produces `unit == "backend.service"`.
- [x] 1.2 Add an `apt` task in `roles/users/tasks/main.yml` ensuring `polkitd` is installed (before the rule-install task). Verify `ansible-playbook -i hosts provision.yml --syntax-check` passes.
- [x] 1.3 In `roles/users/tasks/main.yml`, replace the sudoers-template task with a template task installing `/etc/polkit-1/rules.d/50-deploy-{{ app_name }}.rules` (`owner: root`, `group: root`, `mode: "0644"`, `when: app_service | default('') != ''`), and change the sudoers removal task to run unconditionally (delete `deploy-sudoers.j2`). Verify the role applies cleanly.

## 2. Deploy script

- [x] 2.1 In `scripts/switch_release.sh`, change the heredoc's `sudo systemctl restart $app` to `systemctl restart $app`. Verify a real `switch_release.sh <app> <host>` run restarts the service with no sudo and no password prompt.

## 3. Documentation

- [x] 3.1 Update `README.md`, `AGENTS.md`, and `scripts/README.md`: replace "scoped sudoers rule" language with the polkit rule (`/etc/polkit-1/rules.d/50-deploy-<app>.rules`), drop `sudo` from the documented restart/renewal commands, and note `sudo systemctl` as an app user no longer works. Verify `rg -n "sudoers|sudo systemctl" README.md AGENTS.md scripts/README.md` returns only intentional mentions.

## 4. Verification

- [x] 4.1 Re-run `ansible-playbook -i hosts provision.yml` and confirm on the host: `50-deploy-<app>.rules` exists per service-backed slot, `/etc/sudoers.d/deploy-*` is gone for all slots, and `polkitd` is installed+active.
- [x] 4.2 As each app user verify the grant: `systemctl restart <own>` succeeds (also with a flag like `--no-pager`), `systemctl restart <other-slot>` and `systemctl daemon-reload` are denied, `sudo -l` reports nothing, and `systemctl status <own>` still works unauthenticated.

## Workflow follow-up

- Archive the change after the project's review requirements are satisfied.
- Verify the archived result.
