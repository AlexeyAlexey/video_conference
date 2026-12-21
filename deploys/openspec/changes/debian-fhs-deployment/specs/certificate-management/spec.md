# Spec Delta

## Purpose

Produces the self-signed TLS material and JWT keys the stack needs on the
control node, and delivers each piece only to the hosts that use it, so apps
may live on different servers.

## ADDED Requirements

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
Private keys SHALL be delivered only to hosts whose app terminates TLS or
signs tokens with them. Public material (certs, public keys) MAY go wherever
needed. Certs SHALL land under `/etc/ssl/certs/` and keys under
`/etc/ssl/private/` with group `ssl-cert` (or under `/etc/<app>/` with
equivalent restrictions).

#### Scenario: Key stays on its host
- **WHEN** the media key and cert are distributed
- **THEN** the private key exists only on hosts whose service reads it, owned
  `root:ssl-cert` mode `0640`

### Requirement: Cert hash availability
The SHA-256 fingerprint of the media certificate SHALL be derivable during the
backend deployment so `HTTP3_SERVER_CERT_HASH` can be rendered into the
backend env file.

#### Scenario: Hash rendered into env
- **WHEN** the backend env file is rendered on the backend host
- **THEN** `HTTP3_SERVER_CERT_HASH` equals the SHA-256 fingerprint of the
  media certificate in use

### Requirement: Documented renewal
The README SHALL document that renewing the short-lived media cert means
re-running the certs playbook followed by affected app playbooks/restarts; no
automatic renewal is required.

#### Scenario: Operator renews cert
- **WHEN** the media cert nears expiry
- **THEN** following the README procedure regenerates and redistributes it
