# Proposal

## Why

The deployment model silently assumes one app slot per host: slot config lives
in `group_vars/<slot>`, so a host that joins two slot groups gets a merged —
and therefore wrong — `app_name`, `app_service`, `ssl_*` paths, and
`cert_kinds`. User provisioning has a single all-hosts entry point
(`provision.yml`), ports are duplicated as `host_port` inventory vars, and
each slot group is hard-wired to exactly one host. Apps cannot be deployed
independently, cannot share a server, and cannot scale to multiple hosts
without these assumptions breaking.

## What Changes

- **Slot config moves out of `group_vars/<slot>`** into `slots/<slot>/`
  files loaded per play via `vars_files`, so a host can belong to multiple
  slot groups without variable collision. **BREAKING**: `group_vars/<slot>`
  files are removed; `host_port` moves from inventory host vars into slot
  config.
- **Each app playbook becomes self-contained**: `hosts: <slot>` loads that
  slot's vars and applies `roles: [users, <slot>]` — running `backend.yml`
  alone provisions the backend user, dirs, env file, and unit on every host
  in the `backend` group, and nothing else.
- **`provision.yml` becomes one users-play per slot** — a users-only
  aggregate where `--limit <slot>` provisions a single app's users without
  touching other slots.
- **Slot groups map to N hosts** — adding a line to `[stream_server]`
  deploys another stream server with its own user, the slot's shared
  cert, and its own release lifecycle. `ca_local` stays exactly-one
  (already asserted).
- **Per-slot leaf certificates replace per-host leaves** — each TLS slot
  gets one leaf (`<slot>.key`/`.crt`) generated and signed on the
  `ca_local` host under the `ca_local` user, with SAN covering every host
  in the slot's group; all hosts of a slot serve the same cert+key.
  Adding a host to a slot re-issues its leaf with the expanded SAN.
  **BREAKING / trade-off**: shared leaves mean shared private keys — leaf
  keys now transit the control node and persist on the CA host under
  `ca_local`, dropping the "keys never leave their host" property. Old
  per-host `server.*`/`media.*` material is removed as stale.
- **Single media hash again** — all stream_server hosts share the media
  leaf, so `media.sha256` stays a single artifact and every stream-server
  admin record takes the same `cert_hash`.
- **Per-slot root SSH key** — `ansible_ssh_private_key_file` defaults to a
  shared key and is overridable per group/host; co-located slots necessarily
  share the machine's root key (documented caveat).

Explicitly out of scope: scaling `backend` past one host — `stream_admin_url`,
`signaling_admin_url`, and the frontend nginx upstream all resolve
`groups['backend'][0]` and keep that single-backend assumption.

## Capabilities

### New Capabilities

None — this restructures how existing capabilities are provisioned.

### Modified Capabilities

- `server-provisioning`: provisioning becomes per-slot (play-scoped slot
  vars, users role runnable per app, self-contained app playbooks); hosts may
  carry multiple slots; slot groups may carry multiple hosts; per-slot
  overridable root SSH key.
- `certificate-management`: leaf certs become per-slot shared leaves (one
  key+CSR per slot, generated on the CA host, distributed to every host in
  the slot's group); SAN covers all hosts in a slot; scoping rules follow
  slot membership rather than single hosts.
- `local-ca`: leaf keys and CSRs are generated on the CA host itself
  instead of on each leaf host, and leaf private keys transit the control
  node during distribution.

## Impact

- `provision/group_vars/<slot>` → `provision/slots/<slot>` (file move;
  vars/vault directory layout preserved).
- `provision/provision.yml`, `backend.yml`, `stream_server.yml`,
  `signaling_server.yml`, `frontend.yml`, `certs.yml` — play structure and
  `vars_files` wiring.
- `provision/roles/users/` — unchanged tasks; parameters now arrive via slot
  files instead of group vars.
- `provision/roles/certs/` — generate phase folds into sign on the
  `ca_local` host (per-slot leaf key+CSR under `/var/lib/ca_local/`),
  distribute copies each slot's `<slot>.key`+`.crt` to its hosts and
  removes stale per-host material; `media.sha256` stays single.
- `provision/slots/<slot>/` — `ssl_*_path` values become `<slot>.key`/`.crt`.
- `provision/hosts` — hosts get real names (removes the group-name ==
  host-name warnings); `host_port` removed from host lines.
- `README.md` / `AGENTS.md` — command docs, co-location caveats,
  single-backend assumption, per-host `cert_hash` renewal step.
- Deploy scripts under `scripts/` are untouched: they already take
  `<app> <host>` arguments and authenticate as the app user.
