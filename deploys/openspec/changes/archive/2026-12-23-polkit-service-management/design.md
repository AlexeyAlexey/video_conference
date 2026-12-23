# Design

## Context

Today `roles/users` templates `/etc/sudoers.d/deploy-<app>` granting
`NOPASSWD` for exact-argv `systemctl` calls, and `switch_release.sh` ends
with `sudo systemctl restart <app>`. `systemctl` actually speaks to systemd
over D-Bus; authorization for `org.freedesktop.systemd1.manage-units` goes
through polkit, which is already installed and active on the target host
(`polkitd` 122). Several app slots can share one host, so grants must be
scoped per user AND per unit. Unit `app_service` group vars hold bare names
(`backend`, not `backend.service`).

## Goals / Non-Goals

**Goals:**
- The app user manages exactly its own unit via `systemctl` — no sudo, no
  uid change, semantic (unit+verb) matching that ignores flags.
- All other units and all other administrative actions stay root-only.
- One shared mechanism in `roles/users`, driven by the existing
  `app_service` conditional, so `frontend` (no service) stays rule-free.

**Non-Goals:**
- No migration to `systemctl --user` units or service-level changes
  (`User=`, `AmbientCapabilities`, sandboxing all stay as-is).
- No new capability beyond what the sudoers rule already enabled — `daemon-
  reload`, `enable`/`disable`, `mask`, `kill` stay root-only.
- No runtime self-restart contract for the apps (the grant permits it, but
  nothing requires or documents it).

## Decisions

**Polkit rules.d over the alternatives.** A JavaScript rule in
`/etc/polkit-1/rules.d/` is the canonical way to scope `manage-units`.
Alternatives rejected: keeping sudoers (argv matching broke on
`--no-pager`; grants a root command rather than a unit permission), and
`--user` services (cannot take `AmbientCapabilities`, so backend's
`CAP_NET_BIND_SERVICE` for `:443` would break; needs lingering).

**Rule shape.** Per service-backed slot, template
`/etc/polkit-1/rules.d/50-deploy-<app>.rules` (`root:root 0644`):

```js
polkit.addRule(function(action, subject) {
    var verbs = ["start", "stop", "restart", "try-restart", "reload",
                 "reload-or-restart", "try-reload-or-restart",
                 "reset-failed"];
    if (action.id == "org.freedesktop.systemd1.manage-units" &&
        subject.user == "<app>" &&
        action.lookup("unit") == "<app>.service" &&
        verbs.indexOf(action.lookup("verb")) >= 0) {
        return polkit.Result.YES;
    }
    return polkit.Result.NOT_HANDLED;
});
```

- `action.lookup("unit")` returns the canonical unit name, so the template
  renders `{{ app_service }}.service` — `app_service` is bare in
  group_vars.
- `NOT_HANDLED` (not `NO`) on fallthrough keeps every other default policy
  intact.
- `reset-failed` is whitelisted because `restart` on a crash-looping unit
  works, but ops will want `reset-failed` for the counters too.
- `status`/`show`/`list-*` need no grant — read actions are allowed to all
  local users by default policy, so they stay out of the whitelist.

**Removal ordering inside the role.** Install the polkit rule task first,
then remove `/etc/sudoers.d/deploy-<app>` unconditionally (all slots — the
frontend already hits the existing absent task). `polkitd` watches
`rules.d` and reloads on change, so no handler is needed.

**Package task.** `polkitd` present on the current host, but the role
ensures it (`apt`) so minimal images without it still honor the rules.

**Script change.** `switch_release.sh` drops `sudo` —
`systemctl restart <app>` as the app user. Polkit's YES answer needs no
authentication agent, so it works over non-interactive SSH.

## Risks / Trade-offs

- Host missing `polkitd` → `systemctl` fails for everyone → the role
  installs the package before installing rules.
- A typo'd rule silently denies → post-provision manual check
  (`systemctl restart <app>` as the app user) is part of the migration
  verification; `visudo`-style validation doesn't exist for rules.d, so
  keep the template trivial.
- `sudo systemctl ...` muscle memory now fails → documented in
  README/AGENTS/scripts README; failure is loud and harmless.
- If a unit ever gains `PrivateNetwork=yes`, in-service calls to the
  system bus (and thus self-restart) break → noted, not prevented.
- Removing the sudoers file is a hard cut — nothing else uses it →
  rollback is re-adding the template + playbook run.

## Migration Plan

1. Re-run `provision.yml` (users role): polkit rule installed, sudoers
   file removed, `polkitd` ensured — atomic per host.
2. Deploy updated `switch_release.sh`; verify `systemctl restart <app>`
   works as each app user and `sudo` is gone (`sudo -l` shows nothing).
3. Rollback: revert the role/script commit and re-run `provision.yml` to
   restore the sudoers rule.
