# Proposal

## Why

App users currently manage their service through a scoped sudoers rule that
runs `systemctl` as root. The argv-string matching is fragile — it broke on a
harmless extra flag (`--no-pager` produced a password prompt) — and the model
is wider than needed: a grant to invoke a root command, not a grant over the
unit itself. Polkit is the mechanism systemd provides for exactly this:
authorize `manage-units` per user, per unit, per verb — semantically, so
flags can't break the match, and no uid ever becomes root.

## What Changes

- **BREAKING** for ops habits, not automation: `/etc/sudoers.d/deploy-<app>`
  is removed for all slots. `sudo systemctl ...` as an app user stops
  working; the same call without `sudo` is what works.
- `roles/users` installs `/etc/polkit-1/rules.d/50-deploy-<app>.rules` for
  slots with `app_service` set, granting the app user `manage-units` on its
  own unit only, for `start`, `stop`, `restart`, `try-restart`, `reload`,
  `reload-or-restart`, `try-reload-or-restart`, and `reset-failed`. Slots
  with no service (frontend) get no rule — unchanged.
- `roles/users` ensures the `polkitd` package is installed so the rule is
  honored on images that don't ship it.
- `scripts/switch_release.sh` calls `systemctl restart <app>` directly — no
  `sudo`.
- Docs (`README.md`, `AGENTS.md`, `scripts/README.md`) updated: "scoped
  sudoers rule" becomes "scoped polkit rule".

## Capabilities

### New Capabilities

(none — the mechanism behind an existing privilege changes; no new durable
capability is introduced)

### Modified Capabilities

- `server-provisioning`: the "Scoped service restart privilege" requirement
  moves from a sudoers `NOPASSWD` rule to a polkit `manage-units` rule, and
  widens from restart-family to the full start/stop/reload family plus
  `reset-failed`.
- `app-release-deployment`: the "Restart through scoped sudo" requirement
  becomes restart through a polkit-authorized `systemctl` call — still no
  root SSH, but also no `sudo` invocation in the deploy path.

## Impact

- `provision/roles/users/tasks/main.yml`: replace the sudoers template task
  with a polkit rules template task; make the sudoers removal unconditional;
  add a `polkitd` package task.
- `provision/roles/users/templates/`: `deploy-sudoers.j2` deleted,
  `deploy-polkit.rules.j2` added.
- `scripts/switch_release.sh`: drop `sudo`.
- `README.md`, `AGENTS.md`, `scripts/README.md`: wording updates.
- Requires `polkitd` active on target hosts (present on the current host;
  the package task keeps other images portable).
- No changes to app code, env files, unit `User=` settings, or the
  frontend's permission model.
