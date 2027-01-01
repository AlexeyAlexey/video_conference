# Spec Delta

## ADDED Requirements

### Requirement: Per-host key and CSR generation
Each TLS-terminating host SHALL generate its own private key and CSR in
place; the private key SHALL be written directly under
`/etc/ssl/private/` on that host and SHALL never be transmitted to the
control node or any other host. Re-running the playbook SHALL keep an
existing key — only certificates rotate.

#### Scenario: Key never leaves its host
- **WHEN** the certs playbook generates leaf material for `backend`,
  `frontend`, `signaling_server`, and `stream_server` hosts
- **THEN** each host's private key exists only on that host, and only
  CSRs and signed certificates transit the control node

#### Scenario: Key stable across renewals
- **WHEN** a leaf certificate is renewed by re-running the playbook
- **THEN** the host's existing private key is reused and the new
  certificate is issued against it

## REMOVED Requirements

### Requirement: Control-node generation
**Reason**: Leaf keys are now generated per host so they never leave
the machine that uses them; certificate issuance moved to the `ca_local`
CA host, so "generated once on the control node" no longer describes the
system.
**Migration**: On the first run of the new certs playbook, every host
generates its own key and receives a CA-signed certificate; users
replace per-port browser exceptions with a one-time `ca_local.crt`
import.

## MODIFIED Requirements

### Requirement: Media certificate validity
The media certificate used for WebTransport SHALL have a validity of at
most 13 days, per the browser `serverCertificateHashes` requirement, and
SHALL be issued by the `ca_local` CA rather than self-signed.

#### Scenario: Cert expiry within limit
- **WHEN** the media certificate is issued
- **THEN** its not-after date is 12 days or fewer from issuance and its
  issuer is the `ca_local` root

### Requirement: Scoped distribution
Private keys SHALL exist only on the host whose app terminates TLS with
the corresponding certificate: the media key SHALL exist only on the
`stream_server` host; each service host's key SHALL exist only on its
own `backend`, `frontend`, or `signaling_server` host. Public material
(certs, CSRs, the CA cert) MAY go wherever needed. Certs SHALL land
under `/etc/ssl/certs/` and keys under `/etc/ssl/private/` with group
`ssl-cert`.

#### Scenario: Key stays on its host
- **WHEN** leaf material is in place
- **THEN** each host's private key exists only on that host, owned
  `root:ssl-cert` mode `0640`, and no key exists on the control node

#### Scenario: Service key scoped to its three slots
- **WHEN** certs are distributed
- **THEN** the `backend`, `frontend`, and `signaling_server` hosts each
  hold only their own service key, and no service key exists on the
  `stream_server` host or the control node

### Requirement: Service certificate validity
Each non-WebTransport TLS endpoint (`backend`, `frontend` nginx,
`signaling_server`) SHALL serve its own CA-issued certificate with a
validity of about 365 days, free of the WebTransport two-week limit,
whose SAN covers only that host.

#### Scenario: Service cert expiry
- **WHEN** a host's service certificate is issued
- **THEN** its not-after date is roughly 365 days from issuance, its
  issuer is `ca_local`, and its SAN lists only that host's `host` value

#### Scenario: Media rotation leaves service cert untouched
- **WHEN** the routine media-cert renewal runs
- **THEN** every service host's certificate and key are unchanged

### Requirement: Signaling server cert distribution
The signaling_server host SHALL terminate TLS in-app with its own
CA-issued certificate and key under `/etc/ssl/certs/` and
`/etc/ssl/private/` respectively, because no reverse proxy sits in
front of it.

#### Scenario: Key delivered to signaling host
- **WHEN** the certs playbook runs
- **THEN** the signaling_server host holds its own cert and key owned
  `root:ssl-cert`, and the `signaling_server` user can read the key
  through its `ssl-cert` group membership

### Requirement: Media cert scoped to stream server
The media certificate and key SHALL exist only on the `stream_server`
host — generated there, CA-signed via its own CSR, SAN covering the
stream host — and no other slot receives or serves the media cert.

#### Scenario: Media material stays on stream host
- **WHEN** the certs playbook runs
- **THEN** only the `stream_server` host holds media cert and key, and
  no `backend`, `frontend`, or `signaling_server` host holds the media
  private key

### Requirement: Media cert hash artifact
When the media certificate is issued, a file containing the hex SHA-256
of the signed certificate's DER encoding SHALL be written to the control
node alongside the other certs artifacts, so the value can be copied
into the stream server's `cert_hash` admin record without running
openssl by hand.

#### Scenario: Hash file regenerated with cert
- **WHEN** the media cert is issued or re-issued
- **THEN** the hash file contains the hex SHA-256 of the new
  certificate's DER encoding

### Requirement: Documented renewal
The README SHALL document three separate renewal procedures: renewing
the short-lived media cert (re-running the certs playbook, refreshing
the stream server's `cert_hash` record, restarting `stream_server` — no
other service is touched), renewing service leaf certs (re-running the
playbook after bumping `service_cert_not_after`, restarting `backend`
and `signaling_server`, reloading nginx), and renewing the CA (bumping
`ca_not_after`, re-issuing all leaves, re-importing the root on every
host and for every user). No automatic renewal is required.

#### Scenario: Operator renews cert
- **WHEN** the media cert nears expiry
- **THEN** following the README procedure re-issues and redistributes it
  to `stream_server`, brings the `cert_hash` record back in sync, and
  restarts `stream_server` only — `backend`, `signaling_server`, and
  nginx keep running

#### Scenario: Operator renews service cert
- **WHEN** a service cert nears expiry
- **THEN** following the README procedure re-issues and redistributes
  certs to `backend`, `frontend`, and `signaling_server` hosts, restarts
  `backend` and `signaling_server`, and reloads nginx — with no
  `cert_hash` update needed

#### Scenario: Operator renews CA
- **WHEN** the CA cert nears expiry
- **THEN** following the README procedure re-issues the root, re-issues
  every leaf under it, redistributes the root to all managed hosts, and
  documents that users must re-import it once
