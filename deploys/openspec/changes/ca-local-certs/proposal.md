# Proposal

## Why

Both certificates are self-signed, so every user must accept a browser
exception per `host:port` (`:8443` and `:4001` separately), every leaf
renewal re-prompts them, and the stream_server→backend TLS call has to pin
the leaf cert as a fake CA that must be re-pinned on each rotation. A local
root CA — `ca_local` — issues all leaf certs; trusting that one root makes
every endpoint validate normally, and leaf rotation becomes invisible to
clients.

## What Changes

- **New `ca_local` slot**: a dedicated OS user on a designated managed host
  (inventory group `ca_local`, exactly one host) owns the CA material under
  `/var/lib/ca_local/`. The CA private key is created there and never
  leaves that host — the operator's workstation holds no signing key.
- **CA-issued leaf certs**: the `certs` role stops self-signing. Each
  TLS-terminating host generates its own private key and CSR in place
  (the key never leaves the machine, is never transmitted, and never
  touches the control node), the CSR is routed through the control node to
  the CA host, and `ca_local` signs it via `provider: ownca` running as
  `become_user: ca_local`.
- **Per-host leaf certs**: the shared `server.crt` becomes one cert per
  host, SAN covering only that host — a key compromise affects one
  machine. `media.crt` remains the stream_server's own cert: CA-signed,
  still ≤ 13 days, still pinned via `cert_hash` (**unchanged** renewal
  cadence and hash flow).
- **Trust distribution**: `ca_local.crt` is installed on every managed
  host under `/usr/local/share/ca-certificates/` plus
  `update-ca-certificates`, so internal service-to-service TLS
  (stream_server→backend) validates against the real CA. End users import
  the root into their browser/OS trust store **once**, replacing the
  per-port exceptions.
- **`certs.yml` restructured** into three plays: generate keys/CSRs on TLS
  hosts → sign on the `ca_local` host → distribute signed certs and the CA
  cert.
- CA validity pinned by a new absolute `ca_not_after` default (~10 years),
  same deliberate-bump renewal pattern as `service_cert_not_after`.

## Capabilities

### New Capabilities

- `local-ca`: the `ca_local` certificate authority — a dedicated OS user
  on one managed host holds the long-lived root key, signs CSRs routed
  through the control node, and its root cert is trusted by every managed
  host's system store.

### Modified Capabilities

- `certificate-management`: leaf generation moves from self-signed on the
  control node to per-host keys + CSRs signed by `ca_local`; distribution
  gains the CA cert and system-trust installation; the single shared
  service cert becomes per-host certs; renewal docs gain a CA renewal
  procedure while the media `cert_hash` cadence is unchanged.

## Impact

- `provision/roles/certs/` — tasks rewritten around per-host CSR
  generation and ownca signing; `defaults/main.yml` gains `ca_not_after`
  and CA-host vars.
- `provision/certs.yml` — one play becomes three (keys/CSRs → sign →
  distribute/trust).
- `provision/hosts` — new `ca_local` group (one host; may co-locate with
  an existing slot).
- `provision/group_vars/ca_local.yml` — new slot config: `app_name`,
  no `app_service` (users role creates user + dirs, no polkit), CA dirs.
- `provision/group_vars/*/ssl_*_path` — unchanged paths, different
  ownership of what lands there.
- `README.md` — cert sections rewritten: CA bootstrap, per-host leaf
  model, user trust import, three renewal procedures.
- First `certs.yml` run after this change: every leaf re-issues under the
  CA; users replace per-port exceptions with one root import; one
  `cert_hash` refresh.
