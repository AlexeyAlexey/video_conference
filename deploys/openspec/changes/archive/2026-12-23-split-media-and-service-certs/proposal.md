# Proposal

## Why

The single shared 12-day self-signed cert exists only because WebTransport
`serverCertificateHashes` pinning requires a validity of at most ~14 days —
a constraint that applies solely to `stream_server`. Every other consumer
(backend's HTTPS endpoint, frontend nginx on `:8443`, signaling_server on
`:4001`) inherits the short life for no benefit and pays for it on every
rotation: browsers re-prompt for cert exceptions, backend and
signaling_server must restart, nginx must reload. Splitting the material
into a stream-only 12-day media cert and a shared 365-day service cert
shrinks the routine rotation to `stream_server` alone.

## What Changes

- The certs role generates **two** certificates on the control node instead
  of one shared `server.crt`/`server.key`:
  - `media.key` / `media.crt` — 12-day self-signed EC cert, SAN limited to
    the stream host, delivered only to `stream_server`.
  - `server.key` / `server.crt` — 365-day self-signed EC cert, SAN covering
    the backend, frontend, and signaling hosts, delivered to those three
    slots only.
- A new `media.sha256` artifact is written on the control node: the hex
  SHA-256 of `media.crt`'s DER encoding, ready to paste into the admin
  portal's `cert_hash` field (replaces the manual `openssl` step).
- `stream_server`'s `ssl_key_path`/`ssl_cert_path` group vars point at
  `media.key`/`media.crt`; backend, signaling_server, and the nginx site
  config keep pointing at `server.*` (no change).
- The service cert uses an absolute `not_after` date so routine media
  rotations don't silently regenerate it; renewal is a deliberate
  date bump.
- `scripts/refresh_stream_cert_hash.sh` is removed — the `cert_hash`
  record is updated manually in the admin portal from `media.sha256`.
- README documents two rotation cadences: the frequent media rotation
  touches only `stream_server`; the rare service rotation restarts backend
  + signaling and reloads nginx — `signaling_server` no longer restarts on
  every 12-day cycle.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `certificate-management`: the "shared media certificate" model becomes
  two certs — a stream-scoped 12-day media cert and a service-scoped
  365-day cert; distribution scoping changes; a cert-hash file artifact is
  added; the renewal procedure splits into two cadences.

## Impact

- `provision/roles/certs/tasks/main.yml` — two generation blocks, hash
  artifact, two scoped distribution pairs.
- `provision/roles/certs/defaults/main.yml` — `media_cert_hosts` splits
  into media/service host lists.
- `provision/group_vars/stream_server.yml` — cert paths change to
  `media.*`.
- `provision/certs.yml` — host list unchanged; role scope decides
  per-host delivery.
- `scripts/refresh_stream_cert_hash.sh` — deleted; `cert_hash` updates are
  a manual admin-portal step.
- `README.md` — registration and renewal procedures.
- App-side `stream_admin_req_opts` TLS fix (external, in the
  stream_server repo) should pin the long-lived service cert rather than
  the media cert so it survives media rotations — noted, not implemented
  here.
