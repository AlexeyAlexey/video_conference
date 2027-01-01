# Design

## Context

Today `provision/roles/certs/tasks/main.yml` generates two self-signed
cert/key pairs on the control node (media: 12-day for WebTransport
pinning; server: ~1yr shared SAN cert) and pushes each pair to the slots
that need it. See proposal.md — Why for motivation. Constraints that
shape the approach:

- Everything is file-based Ansible; there is no CA service and none is
  wanted. Signing is an Ansible task, not a daemon.
- `community.crypto` is already the toolchain (`openssl_privatekey`,
  `openssl_csr`, `x509_certificate`); `provider: ownca` covers CA
  signing without new dependencies.
- The `users` role already supports slots with no `app_service` (skips
  polkit/unit), so `ca_local` needs no special-casing there.
- Managed hosts run Debian (bookworm images) — `update-ca-certificates`
  is available for system trust.
- The media cert's ≤13-day validity and the `cert_hash` admin flow are
  browser-driven and stay.

## Goals / Non-Goals

**Goals:**

- CA private key exists only on the `ca_local` host, owned by the
  `ca_local` user; the control node never holds a signing key.
- Leaf private keys are born on the host that uses them and never leave
  it — the control node transports only CSRs and certs.
- All managed hosts trust `ca_local` via the OS trust store.
- Renewal cadences preserved: media ~12d (+ `cert_hash`), service ~1yr;
  CA ~10yr, deliberate-bump renewal.

**Non-Goals:**

- No online CA / ACME / automated issuance service — signing stays a
  playbook step.
- No passphrase on the CA key (consistent with today's unencrypted leaf
  keys; root on the CA host can read it regardless — see Risks).
- No change to app-side code: `cert_hash` pinning stays; the
  `stream_admin_req_opts` Req fix in the stream_server repo is external
  and only *benefits* from a stable CA to trust.
- No Firefox/enterprise-policy automation for user trust stores —
  README documents the manual import.

## Decisions

### Decision: `ca_local` is a slot, not special infra

Add a `ca_local` inventory group (exactly one host, may co-locate with
an existing slot) plus `group_vars/ca_local.yml` with `app_name:
ca_local` and no `app_service`. `provision.yml` then creates the user
and `/var/lib/ca_local/` via the existing users role; no SSH key needed
(signing runs via `become_user: ca_local` on the root Ansible
connection). Alternatives — a CA user on every host, or CA material on
the control node — were rejected: the first spreads the crown-jewel key,
the second keeps it on the workstation, which is what this change
exists to remove.

### Decision: Per-host keys and CSRs (Option B)

Each TLS host runs `openssl_privatekey` + `openssl_csr` locally, writing
the key straight into `/etc/ssl/private/<name>.key` (`root:ssl-cert
0640`). The control node fetches only the `.csr` files into
`provision/certs/csr/<inventory_host>.csr`, pushes them to the CA host,
and the signed certs come back via `provision/certs/issued/` for
distribution to `/etc/ssl/certs/`. Alternatives considered: keep central
key generation (simpler diff, but leaf keys stay on the workstation and
one service key is shared by three hosts); fetch keys to the control
node (defeats the point).

### Decision: Per-host leaf certs

The shared `server.crt` becomes one cert per service host, SAN =
`DNS:localhost,IP:127.0.0.1,IP:<that host's host var>` — the same
localhost entries today's certs carry, minus the cross-host list. A
compromised key then affects one machine, and the SAN stops leaking
topology. Filenames stay `server.crt`/`server.key` per host, so env
templates and the nginx site config are untouched.

### Decision: Three-play `certs.yml`

```
play 1  hosts: <tls slots>   -> key + CSR in place; fetch CSRs
play 2  hosts: ca_local      -> CA bootstrap (ownca self-signed root,
                                as ca_local) + sign each CSR
                                (provider: ownca, become_user: ca_local)
play 3  hosts: all managed   -> push leaf certs to TLS hosts;
                                install ca_local.crt +
                                update-ca-certificates everywhere
```

Files on the control node are the transport between plays — same
pattern the role already uses, just adding a signing hop. Assert
`groups['ca_local'] | length == 1` at the top of play 2.

### Decision: Validity pinning by absolute dates

Same pattern as `service_cert_not_after`: `ca_not_after` (default
~10y) in `roles/certs/defaults/main.yml`; leaf not_after stays a
relative `+12d` (media — regenerates every run) and absolute
`service_cert_not_after` (service — stable until bumped). Leaf keys are
stable per host; certs rotate on their cadence.

## Risks / Trade-offs

- CA host compromise → all trust is forged → Mitigation: `ca_local` is
  key-only/unused for SSH, the key is `0600 ca_local`, and the threat
  model is documented honestly: this defends the signing key against
  workstation compromise, not against root on the CA host.
- CSR/cert pipeline now crosses hosts three ways → Mitigation: CSRs and
  certs are public material; the role already transports via the
  control node. Keys cross nothing.
- CA expiry bricks everything at once → Mitigation: `ca_not_after` is
  absolute and documented; renewal procedure re-issues root + leaves +
  re-import for users, same deliberate-bump discipline as the service
  cert.
- First run replaces every cert at once → Mitigation: documented as one
  migration step (re-import root, one `cert_hash` refresh, service
  restarts) — same class of disruption as the media/service split
  migration.
- `update-ca-certificates` makes the CA host-trusted for *all* TLS on
  the box, not just stack endpoints → accepted: that is the intended
  semantic of a root CA in the system store.

## Migration Plan

1. Add `ca_local` host to `provision/hosts` and
   `group_vars/ca_local.yml`; run `provision.yml` (creates the user).
2. Run the new `certs.yml`: CA bootstraps on first run, all leaves
   re-issue under it, trust stores populate.
3. Update stream_server `cert_hash` in the admin portal
   (`cat provision/certs/media.sha256`), restart `stream_server`.
4. Restart `backend`/`signaling_server` (new leaf read at boot), reload
   nginx.
5. Every user imports `ca_local.crt` once; per-port exceptions can be
   removed.

Rollback: the old self-signed `server.*`/`media.*` artifacts in
`provision/certs/` are overwritten — keep a copy before first run if a
fast rollback is wanted, since re-running the old playbook from git
history regenerates self-signed material anyway (users then re-add
exceptions).

## Open Questions

None blocking. Minor: whether `ca_local` co-locates on the backend host
or gets its own machine is an inventory choice per deployment; the spec
asserts exactly-one but not which one.
