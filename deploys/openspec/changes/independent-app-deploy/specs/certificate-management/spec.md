# Spec Delta

## ADDED Requirements

### Requirement: Per-slot leaf certificate
Each TLS-terminating slot (`backend`, `frontend`, `signaling_server`,
`stream_server`) SHALL serve exactly one leaf certificate, shared by
every host in its group and, when slots are mapped to the same leaf via
the slot→leaf map, across those slots (e.g. `signaling_server` serves
the `frontend` leaf): the key and CSR are generated on the CA host under
the `ca_local` user, the leaf is CA-signed, and its SAN covers
`localhost`, `127.0.0.1`, and the `host` value of every host in all of
its consuming slots' groups. Adding a host to a slot SHALL re-issue the
leaf it serves with the expanded SAN.

#### Scenario: All slot hosts serve the same cert
- **WHEN** the `stream_server` group contains two hosts and the certs
  playbook runs
- **THEN** both hosts hold an identical `stream_server` certificate and
  key, and its SAN lists both hosts' `host` values

#### Scenario: Scaling re-issues the leaf
- **WHEN** a third host joins the `stream_server` group and the certs
  playbook runs
- **THEN** the `stream_server` leaf is re-issued with a SAN covering all
  three hosts and redistributed to all three

#### Scenario: Leaf key custody
- **WHEN** the certs playbook completes
- **THEN** each slot's leaf private key exists on the CA host under the
  `ca_local` user, on the control node's certs staging area, and on every
  host in the slot — and nowhere else

## REMOVED Requirements

### Requirement: Per-host key and CSR generation
**Reason**: Leaf certs are now shared per slot — every host in a slot
serves the same certificate — so keys and CSRs are generated once per
slot on the CA host instead of once per host on each host. A shared cert
requires a shared private key, which must be distributed to each slot
host; "the private key never leaves its host" can no longer hold.
**Migration**: Re-running the certs playbook generates per-leaf keys and
CSRs on the CA host and distributes each leaf's `<leaf>.key`/`<leaf>.crt`
to its consuming slots' hosts; stale per-host `server.*`/`media.*`
material and orphaned leaves are removed by the playbook.

## MODIFIED Requirements

### Requirement: Scoped distribution
Each leaf's private key SHALL exist only on hosts of the slots that serve
that leaf, on the CA host under `ca_local` custody, and in the control
node's certs staging area during distribution. Public material (certs,
CSRs, the CA cert) MAY go wherever needed. Certs SHALL land under
`/etc/ssl/certs/` and keys under `/etc/ssl/private/` with group
`ssl-cert`.

#### Scenario: Key stays on its host
- **WHEN** leaf material is in place
- **THEN** each host holds only the leaf keys of the slots it serves,
  owned `root:ssl-cert` mode `0640`, and no leaf key exists on hosts
  outside the slot

#### Scenario: Service key scoped to its consuming slots
- **WHEN** certs are distributed
- **THEN** each service leaf's key (`backend`, `frontend`) exists only on
  hosts of the slots that consume it (`frontend` reaches both `frontend`
  and `signaling_server` hosts), the CA host, and control-node staging —
  a host serving only `stream_server` holds no service key

### Requirement: Stream server cert hash freshness
When the shared media certificate rotates, the `cert_hash` recorded for
every stream_server in the backend's admin data SHALL be updated to the
SHA-256 hash of the new certificate's DER encoding — one value for all
stream hosts, since they serve the same leaf — so the
`serverCertificateHashes` value handed to WebTransport clients matches
the cert every stream server presents.

#### Scenario: Hash updated on renewal
- **WHEN** the media cert is regenerated and distributed by the renewal
  procedure
- **THEN** every stream server's `cert_hash` record in the backend's
  stream-server-admin data equals the hex SHA-256 of the new shared DER
  certificate

#### Scenario: Stale hash is detectable
- **WHEN** the shared media cert no longer matches the recorded
  `cert_hash`
- **THEN** following the documented renewal procedure restores the match
  on every stream_server host and clients can connect again

### Requirement: Documented renewal
The README SHALL document three separate renewal procedures: renewing the
short-lived media cert (re-running the certs playbook, refreshing every
stream server's `cert_hash` record with the single new hash, restarting
`stream_server` on its hosts — no other service is touched), renewing
service leaf certs (re-running the playbook after bumping
`service_cert_not_after`, restarting `backend` and `signaling_server`,
reloading nginx), and renewing the CA (bumping `ca_not_after`, re-issuing
all leaves, re-importing the root on every host and for every user). No
automatic renewal is required.

#### Scenario: Operator renews cert
- **WHEN** the media cert nears expiry
- **THEN** following the README procedure re-issues and redistributes it
  to every `stream_server` host, brings all `cert_hash` records back in
  sync, and restarts `stream_server` only — `backend`,
  `signaling_server`, and nginx keep running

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

### Requirement: Signaling server cert distribution
Every signaling_server host SHALL terminate TLS in-app with the shared
`frontend` CA-issued certificate and key under `/etc/ssl/certs/` and
`/etc/ssl/private/` respectively, because no reverse proxy sits in front
of it. The `signaling_server` slot consumes the `frontend` leaf via the
slot→leaf map, so the `frontend` leaf's SAN SHALL cover signaling_server
hosts too.

#### Scenario: Key delivered to signaling host
- **WHEN** the certs playbook runs
- **THEN** every signaling_server host holds the shared `frontend` cert
  and key owned `root:ssl-cert`, and each `signaling_server` user can
  read the key through its `ssl-cert` group membership

### Requirement: Media cert scoped to stream server
The media certificate and key SHALL exist only on `stream_server` hosts —
the same shared leaf on every one of them, CA-signed on the CA host, SAN
covering every stream host — and no other slot's hosts receive or serve
the media cert.

#### Scenario: Media material stays on stream host
- **WHEN** the certs playbook runs
- **THEN** every `stream_server` host holds the shared media cert and
  key, and no `backend`, `frontend`, or `signaling_server`-only host
  holds the media private key

### Requirement: Service certificate validity
Each service leaf (`backend`, `frontend` — the latter also served by
`signaling_server` and `frontend` nginx) SHALL be a CA-issued certificate
with a validity of about 365 days, free of the WebTransport two-week
limit, whose SAN covers every host in all of its consuming slots' groups.

#### Scenario: Service cert expiry
- **WHEN** a service certificate is issued
- **THEN** its not-after date is roughly 365 days from issuance, its
  issuer is `ca_local`, and its SAN lists every `host` value in its
  consuming slots' groups

#### Scenario: Media rotation leaves service cert untouched
- **WHEN** the routine media-cert renewal runs
- **THEN** every service slot's certificate and key are unchanged

### Requirement: Media cert hash artifact
When the media certificate is issued, a file containing the hex SHA-256
of the signed certificate's DER encoding SHALL be written to the control
node alongside the other certs artifacts — one file for the shared leaf —
so the value can be copied into every stream server's `cert_hash` admin
record without running openssl by hand.

#### Scenario: Hash file regenerated with cert
- **WHEN** the media cert is issued or re-issued
- **THEN** the hash file contains the hex SHA-256 of the new shared
  certificate's DER encoding

#### Scenario: One hash serves every stream host
- **WHEN** the `stream_server` group contains multiple hosts
- **THEN** a single hash artifact covers all of them, since every host
  serves the same media certificate
