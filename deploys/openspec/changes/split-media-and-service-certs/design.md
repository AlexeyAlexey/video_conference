# Design

## Context

`roles/certs` generates one self-signed EC cert
(`provision/certs/server.crt`/`server.key`, `selfsigned_not_after: "+12d"`,
SAN covering every inventory host) and pushes it to all four slots. Only
`stream_server`'s WebTransport endpoint needs the ≤14-day life
(`serverCertificateHashes`); backend, frontend nginx, and signaling_server
pay the rotation cost without needing it. See proposal.md — Why.

## Goals / Non-Goals

**Goals:**

- Media cert (`media.crt`/`media.key`, 12d) scoped to `stream_server` only.
- Service cert (`server.crt`/`server.key`, 365d) shared by `backend`,
  `frontend`, `signaling_server`.
- `media.sha256` written on the control node at generation time.
- Routine 12-day rotation touches `stream_server` only; a full
  `certs.yml` re-run does not silently rotate the service cert.

**Non-Goals:**

- Per-app service certs (rejected: more artifacts for no real gain — see
  proposal discussion).
- A local CA / proper PKI (possible later step; out of scope).
- The app-side `stream_admin_req_opts` Req-TLS fix in the stream_server
  repo (external; this change keeps working whether or not it lands).
- Automatic renewal of either cert.

## Decisions

### Naming: `server.*` stays = service cert, `media.*` = stream cert

The backend/signaling group vars and the nginx site template already point
at `/etc/ssl/{private,certs}/server.{key,crt}` — keeping those names for
the long-lived cert means **zero** path changes on those three slots. The
WebTransport material gets the semantically correct `media.*` names, so
only `group_vars/stream_server.yml` (`ssl_key_path`, `ssl_cert_path`)
changes paths. The old
`media_cert_hosts` default splits into `media_cert_hosts: [stream_server]`
and `service_cert_hosts: [backend, signaling_server, frontend]`; the
distribution tasks key off `app_name in <list>` as today.

### Service cert uses an absolute `not_after` — not tags, not `+365d`

`x509_certificate` with `selfsigned_not_after: "+Nd"` is intentionally
non-idempotent: every run, now+N ≠ the existing cert's not_after, so it
regenerates. That's the media cert's rotation mechanism — but for the
service cert it would silently rotate on every routine `certs.yml` run,
re-breaking browser exceptions exactly as today.

Chosen: `service_cert_not_after` in role defaults holds an absolute
ASN.1 time (e.g. `20280101000000Z`). The module then sees the existing
cert matching the param → no regen; renewal is a deliberate var bump.
Alternative considered — a `media`/`service` task-tag split so routine
runs pass `--tags media` — rejected because any *full* `certs.yml` /
`site.yml` re-run would still rotate the service cert. The media cert
keeps `"+12d"`.

### Two generation blocks, same module pattern

Each cert gets `openssl_privatekey` (ECC secp256r1) → `openssl_csr` →
`x509_certificate`, all `delegate_to: localhost, run_once: true`, matching
the existing style. Media SAN: `DNS:localhost,IP:127.0.0.1,IP:<stream
host>` (the existing `groups['all']` map-extract pattern, filtered to the
`stream_server` group). Service SAN: localhost + the three service hosts.
SANs shrink from all-hosts to per-purpose because nothing else consumes
each cert.

### `media.sha256` artifact

A shell task (`openssl x509 -in media.crt -outform DER | sha256sum`)
delegated to localhost writes `provision/certs/media.sha256` (the whole
`provision/certs/` dir is already gitignored). It is the value pasted into
the admin portal's `cert_hash` field — `refresh_stream_cert_hash.sh` is
deleted: the record is now updated manually, so the DB-touching
`bin/backend eval` SSH path goes away.

### Stale files on the stream host

The stream host currently holds `server.crt`/`server.key`; after the
split it must not keep the service **key** (spec: scoped distribution).
The certs role gets `state: absent` tasks for
`/etc/ssl/private/server.key` + `/etc/ssl/certs/server.crt` when
`app_name == 'stream_server'` — and symmetrically `media.*` absent on the
three service hosts — so re-running on an already-provisioned fleet
converges cleanly.

## Risks / Trade-offs

- [First run after this change rotates both certs at once] → one-time
  browser re-prompt on `:8443`/`:4001` and one `cert_hash` refresh; the
  README migration note calls this out. Last time it ever happens for the
  service cert on a schedule.
- [Absolute `not_after` is easy to forget — cert expires silently a year
  out] → README documents that service renewal = bump
  `service_cert_not_after` + re-run; the spec requires the procedure to be
  documented.
- [`stream_admin_req_opts` pin still unresolved app-side] → if that fix
  lands pinning the service cert by file path, `server.crt` (cert only,
  no key) can later be shipped to the stream host — spec-compatible
  (public material MAY go anywhere). Noted in README.
- [Two `certs.yml`-managed keypairs doubles the task block] → the role is
  still <150 lines; duplication is explicit and readable, consistent with
  existing style.

## Migration Plan

1. Re-run `certs.yml` — generates `media.*` + new `server.*` pair,
   distributes each to its hosts, removes stale material.
2. Set the stream server's `cert_hash` in the admin portal to
   `cat provision/certs/media.sha256` — before the restart.
3. Restart `stream_server`; restart `backend` + `signaling_server` and
   reload nginx (new service cert).
4. Rollback: git-revert the role change and re-run `certs.yml` — the old
   single-cert layout is restored (both cert paths come from group vars,
   so nothing else needs to move).

## Open Questions

- Whether the app-side `stream_admin_req_opts` fix will pin the backend's
  cert by file path or by hash — affects only whether `server.crt` also
  gets copied to the stream host later; no spec or task changes needed
  now.
