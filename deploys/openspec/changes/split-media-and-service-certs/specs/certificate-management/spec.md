# Spec Delta

## MODIFIED Requirements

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

## ADDED Requirements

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
