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
Private keys SHALL be delivered only to hosts whose app terminates TLS.
Public material (certs) MAY go wherever needed. Certs SHALL land under
`/etc/ssl/certs/` and keys under `/etc/ssl/private/` with group `ssl-cert`
(or under `/etc/<app>/` with equivalent restrictions).

#### Scenario: Key stays on its host
- **WHEN** the media key and cert are distributed
- **THEN** the private key exists only on hosts whose service reads it, owned
  `root:ssl-cert` mode `0640`

### Requirement: Documented renewal
The README SHALL document that renewing the short-lived media cert means
re-running the certs playbook followed by affected app playbooks/restarts; no
automatic renewal is required.

#### Scenario: Operator renews cert
- **WHEN** the media cert nears expiry
- **THEN** following the README procedure regenerates and redistributes it
