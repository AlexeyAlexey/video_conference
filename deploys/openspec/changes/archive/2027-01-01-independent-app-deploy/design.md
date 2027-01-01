# Design

## Context

See proposal.md — Why. The mechanism that breaks co-location today: slot
config (`app_name`, `app_service`, `app_home`, `app_directories`,
`app_extra_groups`, `ssl_*`, `host_port`, secrets) lives in
`group_vars/<slot>`. Ansible merges all of a host's groups' vars, so a host
in two slot groups sees one colliding set. Several consumers already assume
host-keyed or machine-keyed identity and need no change:

- Stale-cert removal: keyed on `ansible_host` via `media_cert_machines` /
  `service_cert_machines` — machine-keyed.
- `ca_local` uniqueness: asserted `groups['ca_local'] | length == 1`.
- Deploy scripts: `<app> <host>` arguments, app-user SSH — multi-host ready.

## Goals / Non-Goals

**Goals:**
- One host may run multiple slots; one slot may run on multiple hosts.
- Every app playbook deploys its app end to end, provisioning its own user
  first; nothing provisions a slot's users on a host that doesn't run it.
- Slot vars resolve correctly per play on shared hosts.
- Per-slot overridable root SSH key with a shared default.

**Non-Goals:**
- Scaling `backend` past one host: `stream_admin_url`,
  `signaling_admin_url`, and the frontend nginx upstream keep the
  `groups['backend'][0]` single-backend assumption (documented).
- Multiple instances of the same slot on one host (would need user-name
  suffixing — a different change).
- `ca_local` stays exactly one host serving all apps.
- Changing deploy scripts, env-file ownership, or the polkit model.

## Decisions

### 1. Slot config moves to `slots/<slot>/` loaded via per-play `vars_files`

```
provision/
  slots/
    backend/{vars,vault}      # = old group_vars/backend/*
    stream_server.yml         # + host_port folded in (see decision 3)
    signaling_server/{vars,vault}
    frontend.yml
    ca_local.yml
```

Each app playbook loads its own slot file at play scope:

```yaml
# backend.yml
- hosts: backend                      # 1..N hosts, may share with other slots
  become: true
  vars_files:
    - slots/backend/vars
    - slots/backend/vault
  roles: [users, backend]
```

**Why `vars_files` over alternatives.** Group vars merge per host — the bug
itself. Role vars (`roles/<app>/vars/`) namespace cleanly but the `users`
role can't read another role's vars, forcing duplicated slot identity.
`vars_files` are play-scoped: on a shared host, the `hosts: backend` play
loads backend's file, the `hosts: stream_server` play loads stream's — each
play's tasks see the right values. Roles keep reading plain `{{ app_name }}`
etc., so `roles/users` needs **zero task changes**.

Known caveat: vars loaded by an earlier play persist on the host object, so
a play that forgets its `vars_files` silently inherits stale values. Every
slot-scoped play must declare its file — enforced by convention (vars are
simply undefined, failing fast, once `group_vars/<slot>` is gone) and never
reading slot vars in multi-slot plays like `certs.yml` (see decision 4).

### 2. `provision.yml` = one users-play per slot; `<app>.yml` embeds users

```yaml
# provision.yml — users-only aggregate; --limit <slot> narrows to one app
- hosts: backend
  become: true
  vars_files: [slots/backend/vars, slots/backend/vault]
  roles: [users]
- hosts: stream_server
  ...same shape...
# one play per slot, including ca_local
```

Each `<app>.yml` runs `roles: [users, <slot>]`, making it self-contained —
provisioning is idempotent so re-running it inside an app deploy is cheap.
This keeps `site.yml`'s existing order working unchanged.

### 3. `host_port` becomes slot config; `host` stays per-host

`host_port` (443/4433/4001/8443) is an app property, identical for every
host in the slot — but it's currently an inventory host var, which collides
on a shared host. It moves into `slots/<slot>/` keeping the same name so
templates are untouched. `host` (public DNS/IP) stays a per-host inventory
var: SANs, `PHX_HOST`, `SIGNALING_SERVER_HOST` all derive from it, and a
co-located machine has one identity.

Inventory consequence: hosts get real names (`be1`, `st1`, `st2`...), which
also removes the "group and host with same name" warnings. Groups become the
pure slot→hosts mapping.

### 4. One leaf per slot, generated on the CA host

Certs become **per-slot shared leaves**: `backend.*`, `frontend.*`,
`signaling_server.*`, and the media leaf for `stream_server`. Every host
in a slot serves the identical cert+key — that's what makes horizontal
scaling seamless (clients pin one `cert_hash`, SAN covers the slot).

Generation consolidates on the `ca_local` host as the `ca_local` user:
each slot's key+CSR lives under `/var/lib/ca_local/leaves/<slot>/`
(mode `0600`, like the CA key), is signed there by the CA, and the
key+cert pair is distributed to every host in the slot's group. This
collapses the 3-phase flow — the per-host generate phase disappears and
`certs.yml` becomes sign (on `ca_local`) + distribute (on `all`).

**Why CA-host custody over first-host-in-group**: generating on
`groups[<slot>][0]` keeps leaf keys off the CA host but still forces them
through the control node to reach siblings — same exposure, more moving
parts, and renewal needs the key where the CSR/signing lives anyway.

**Honest trade-off**: sharing a cert means sharing a private key — leaf
keys transit the control node's (gitignored) certs staging area and
persist on the CA host. The "key never leaves its host" property from
`ca-local-certs` is dropped deliberately; the CA host becomes the single
custody point for all key material, which fits its role.

SAN = `localhost`, `127.0.0.1`, plus every `host` value in the slot's
group. Membership changes alter the SAN → `x509_certificate` re-issues
and redistributes (media already re-issues every run; service leaves
re-issue on SAN diff or the `service_cert_not_after` bump).

On hosts, leaf files are named `<slot>.key`/`.crt` — a co-located host
holds one pair per slot it serves. Each host's needed set derives from
slot membership (`group_names` ∩ TLS slots), and stale removal removes
both renamed old material (`server.*`, `media.*`) and leaves for slots
the host no longer serves. `ssl_*_path` values in slot files update to
the new names; `media_cert_machines`-style machinery still maps slots →
`ansible_host` for stale-removal correctness.

### 5. `media.sha256` stays a single artifact

All stream_server hosts serve the same leaf, so one hash covers them
all — `sign.yml` keeps writing `certs/media.sha256` from the shared
`stream_server` leaf, and the admin flow becomes "same `cert_hash` value
into every stream-server record, restart each `stream_server`".

### 6. Root SSH key: shared default, per-group/host override

```ini
[all:vars]
ansible_ssh_private_key_file=~/.ssh/deploy_root       # shared default

[stream_server:vars]
ansible_ssh_private_key_file=~/.ssh/stream_root       # optional override
```

A host in two groups can only hold one connection key — documented caveat:
co-located slots share the machine's root key. The app-user authorized key
(`admin_ssh_pubkey_path`) stays global; per-slot override can be added later
without structural change.

### 7. `ca_local` is just another slot

Its `group_vars/ca_local.yml` moves to `slots/ca_local.yml`; it gets a play
in `provision.yml` like every slot (user + dirs, no service). `certs.yml`
phase 2 is untouched — the single-CA assert already lives there.

## Risks / Trade-offs

- **Stale vars leaking between plays on shared hosts** → every slot play
  declares `vars_files`; multi-slot plays (`certs.yml`) never read slot vars
  — the leaf set derives from `group_names` instead.
- **`provision.yml --limit` semantics**: `--limit stream_server` skips other
  plays entirely since they match no hosts — gives the per-app entry point
  without new files.
- **Vars not in `group_vars` anymore means silent undefined vars in a
  misconfigured play** → acceptable: fails fast at template/render time
  rather than silently merging wrong values (the current failure mode).
- **Leaf keys on the CA host + control node** → accepted trade-off for
  shared certs; CA host key custody is `0600` `ca_local`, control-node
  staging is gitignored, and stale removal keeps leaves off hosts that
  don't serve the slot.
- **Renamed leaf files (`server.*`/`media.*` → `<slot>.*`)** → distribute
  phase removes stale material by old and new names; env `ssl_*_path`
  values update in the same change.
- **Inventory rewrite required** for the operator (hosts file is gitignored
  and local) → ship an updated example; `ansible-inventory --list` verifies.

## Migration Plan

1. Move `group_vars/<slot>` → `slots/<slot>`; delete the group_vars dirs;
   fold `host_port` into slot files; keep `group_vars/all` for shared vars.
2. Rewrite playbooks (per-slot plays + `vars_files`); update `cert_kinds`
   and `sign.yml` hash loop; update `hosts` example.
3. Set `ansible_ssh_private_key_file` default in `group_vars/all/vars`.
4. `ansible-playbook --syntax-check` every playbook, then
   `ansible all -m ping` against the migrated inventory.
5. Run `provision.yml` on the existing all-in-one host — idempotent, no
   changes expected — then re-run `certs.yml` and one app playbook.

Rollback: `git revert`; `group_vars` and `slots/` can coexist during the
transition since Ansible ignores unknown dirs — but don't ship that state.
