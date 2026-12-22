# Proposal

## Why

The `stream_server` slot already has its user, FHS directories, scoped
sudoers rule, and media cert/key delivered by `provision.yml` and
`certs.yml`, but nothing turns it into a running service: there is no env
file, no systemd unit, no playbook, and the generic release pipeline breaks
on it. This change completes the deploy story so the WebTransport/QUIC
media server can be provisioned, released, and renewed like `backend`.

## What Changes

- Add `provision/roles/stream_server/` rendering
  `/etc/stream_server/stream_server.env` (`root:stream_server 0640`) and
  `/etc/systemd/system/stream_server.service` — mirrors `roles/backend`,
  minus the sqlite install and minus `CAP_NET_BIND_SERVICE` (port 4433 is
  unprivileged).
- Add `provision/stream_server.yml` (`hosts: stream_server`) and import it
  in `site.yml` after `certs.yml`.
- Render the env contract the release requires: `MIX_ENV=prod`
  (runtime.exs calls `System.fetch_env!("MIX_ENV")`), `HOST`, `PORT`,
  `SSL_CERT_PATH`, `SSL_KEY_PATH`, `STREAM_ADMIN_URL`.
- Make `scripts/switch_release.sh` tolerate releases that ship no
  `bin/migrate` (stream_server has no database) instead of aborting before
  the service restart.
- Extend the media-cert renewal path so a rotated cert also refreshes the
  `stream_servers.cert_hash` record in the backend's
  `stream_server_admin.db` and restarts `stream_server.service` — the
  WebTransport `serverCertificateHashes` value clients pin is served from
  that record, so a stale hash rejects every client after rotation.
- Document the stream_server deploy + registration + renewal procedure in
  `README.md` (and the resolved deferred note in `AGENTS.md`).

## Capabilities

### New Capabilities
- `stream-server-serving`: the stream_server service runs as its own user
  from a root-managed env file, binds its QUIC/WebTransport port over UDP
  and TCP with the shared media certificate, and is wired to the backend's
  stream-server-admin endpoint for client-auth key lookups.

### Modified Capabilities
- `app-release-deployment`: the migrate step becomes conditional — a
  release that ships no migrate command switches cleanly rather than
  failing.
- `certificate-management`: renewal gains refreshing the stream_server
  `cert_hash` record in the backend admin DB and restarting the
  stream_server service, not only redistributing cert material.

## Impact

- **Code**: new `provision/roles/stream_server/` (tasks + env template +
  service template), `provision/stream_server.yml`, `site.yml`,
  `scripts/switch_release.sh`, a cert-hash refresh step
  (script or playbook task), `README.md`, `AGENTS.md`, possibly
  `group_vars/stream_server.yml` (e.g. `stream_admin_url`).
- **External prerequisite** (stream_server repo, out of this repo's
  scope): the public-key fetch uses Req against the backend's HTTPS-only
  self-signed endpoint; `stream_admin_req_opts` must be configured (e.g.
  pinning the media cert as CA) or client auth fails. Documented as a
  dependency, implemented in the app repo.
- **Operations**: initial stream_server registration in the backend admin
  portal is manual (admin UI or `bin/backend eval` — the Mix task does not
  ship in the release); UDP/4433 must be reachable (no firewall management
  exists in the project).
