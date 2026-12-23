# Certificate Management Specification

## Purpose

Produces the self-signed TLS material the stack needs on the control node,
and delivers each piece only to the hosts that use it, so apps may live on
different servers.

## Requirements

### Requirement: Control-node generation
Certificates and keys SHALL be generated once on the Ansible control node,
not per target host, so every host receives consistent material regardless of
which server an app lands on.

#### Scenario: Single generation for two hosts
- **WHEN** `backend` and `stream_server` are on different hosts and the certs
  playbook runs
- **THEN** both hosts receive material generated once on the control node

### Requirement: Media certificate validity
The self-signed media certificate used for WebTransport SHALL have a validity
of at most 13 days, per the browser `serverCertificateHashes` requirement.

#### Scenario: Cert expiry within limit
- **WHEN** the media certificate is generated
- **THEN** its not-after date is 12 days or fewer from issuance

### Requirement: Scoped distribution
Private keys SHALL be delivered only to hosts whose app terminates TLS with
the corresponding certificate: the media key SHALL go only to the
`stream_server` host; the service key SHALL go only to the `backend`,
`frontend`, and `signaling_server` hosts. Public material (certs) MAY go
wherever needed. Certs SHALL land under `/etc/ssl/certs/` and keys under
`/etc/ssl/private/` with group `ssl-cert` (or under `/etc/<app>/` with
equivalent restrictions).

#### Scenario: Key stays on its host
- **WHEN** the media key and cert are distributed
- **THEN** the private key exists only on the `stream_server` host, owned
  `root:ssl-cert` mode `0640`

#### Scenario: Service key scoped to its three slots
- **WHEN** the service key and cert are distributed
- **THEN** the service private key exists only on the `backend`,
  `frontend`, and `signaling_server` hosts, owned `root:ssl-cert` mode
  `0640`, and is absent from the `stream_server` host

### Requirement: Stream server cert hash freshness
When the media certificate rotates, the `cert_hash` recorded for the
stream_server in the backend's admin data SHALL be updated to the SHA-256
hash of the new certificate's DER encoding, so the
`serverCertificateHashes` value handed to WebTransport clients matches the
cert the service actually presents.

#### Scenario: Hash updated on renewal
- **WHEN** the media cert is regenerated and distributed by the renewal
  procedure
- **THEN** the stream server's `cert_hash` record in the backend's
  stream-server-admin data equals the hex SHA-256 of the new DER
  certificate

#### Scenario: Stale hash is detectable
- **WHEN** the media cert on the stream_server host no longer matches the
  recorded `cert_hash`
- **THEN** following the documented renewal procedure restores the match
  and clients can connect again

### Requirement: Documented renewal
The README SHALL document two separate renewal procedures: renewing the
short-lived media cert (re-running the certs playbook for the media
material, refreshing the stream server's `cert_hash` record in the backend
admin data, and restarting `stream_server` — no other service is touched)
and renewing the long-lived service cert (redistributing it, restarting
`backend` and `signaling_server`, and reloading nginx on the frontend
host). No automatic renewal is required for either.

#### Scenario: Operator renews cert
- **WHEN** the media cert nears expiry
- **THEN** following the README procedure regenerates and redistributes it
  to `stream_server`, brings stream_server's cert hash record back in
  sync, and restarts `stream_server` only — `backend`,
  `signaling_server`, and nginx keep running on the unchanged service cert

#### Scenario: Operator renews service cert
- **WHEN** the service cert nears expiry
- **THEN** following the README procedure regenerates and redistributes it
  to `backend`, `frontend`, and `signaling_server` hosts, restarts
  `backend` and `signaling_server`, and reloads nginx — with no
  `cert_hash` update needed

### Requirement: Signaling server cert distribution
The shared service certificate and private key SHALL be delivered to the
signaling_server slot's host under `/etc/ssl/certs/` and
`/etc/ssl/private/` respectively, because the app terminates TLS in-app
with no reverse proxy in front of it.

#### Scenario: Key delivered to signaling host
- **WHEN** the certs playbook runs
- **THEN** the signaling_server host receives `server.crt` and `server.key`
  owned `root:ssl-cert`, and the `signaling_server` user can read the key
  through its `ssl-cert` group membership

### Requirement: Service certificate validity
A second self-signed certificate, the service cert, SHALL be generated for
the non-WebTransport TLS endpoints (`backend`, `frontend` nginx, and
`signaling_server`) with a validity of about 365 days, free of the
WebTransport two-week limit.

#### Scenario: Service cert expiry
- **WHEN** the service certificate is generated
- **THEN** its not-after date is roughly 365 days from issuance and its
  SAN covers the backend, frontend, and signaling_server hosts

#### Scenario: Media rotation leaves service cert untouched
- **WHEN** the routine media-cert renewal runs
- **THEN** the service certificate and key on the control node and on the
  target hosts are unchanged

### Requirement: Media cert scoped to stream server
The media certificate and key SHALL be delivered only to the
`stream_server` host, and its SAN SHALL cover the stream host — no other
slot receives or serves the media cert.

#### Scenario: Media material stays on stream host
- **WHEN** the certs playbook runs
- **THEN** only the `stream_server` host receives `media.crt` and
  `media.key`, and no `backend`, `frontend`, or `signaling_server` host
  holds the media private key

### Requirement: Media cert hash artifact
When the media certificate is generated on the control node, a file
containing the hex SHA-256 of the certificate's DER encoding SHALL be
written alongside it, so the value can be copied into the stream server's
`cert_hash` admin record without running openssl by hand.

#### Scenario: Hash file regenerated with cert
- **WHEN** the media cert is generated or regenerated
- **THEN** the hash file next to it contains the hex SHA-256 of the new
  certificate's DER encoding
