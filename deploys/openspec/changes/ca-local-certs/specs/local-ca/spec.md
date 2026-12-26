# Spec Delta

## Purpose

A local root certificate authority, `ca_local`, issues every TLS leaf
certificate in the stack. Its private key lives on a designated managed
host under a dedicated OS user, and its root certificate is trusted by
every managed host and — once imported — by every user's browser.

## ADDED Requirements

### Requirement: Dedicated CA host and user
Exactly one managed host SHALL be designated the CA host via the
`ca_local` inventory group. On it, a `ca_local` OS user SHALL own the CA
material under its home (`/var/lib/ca_local/`); the user SHALL have no
service, no polkit rule, and no interactive login requirement — signing
runs as that user via privilege drop from the Ansible connection.

#### Scenario: CA slot creates user, not service
- **WHEN** the provisioning playbook runs against the `ca_local` host
- **THEN** the `ca_local` user and `/var/lib/ca_local/` exist, and no
  systemd unit or polkit rule is created for the slot

#### Scenario: Exactly one CA host enforced
- **WHEN** the certs playbook runs
- **THEN** it fails early if the `ca_local` group does not contain
  exactly one host

### Requirement: CA key custody
The CA private key SHALL be created on the CA host, owned `ca_local`
mode `0600`, and SHALL never be copied off that host — neither to the
control node nor to any other managed host.

#### Scenario: Workstation never holds signing key
- **WHEN** the certs playbook completes
- **THEN** no CA private key exists in the control node's certs
  directory or on any host other than the `ca_local` host

### Requirement: CA certificate
The CA certificate SHALL be a self-signed root (basic constraints
`CA:TRUE`) with a long validity pinned by an absolute `ca_not_after`
default, so routine playbook runs do not rotate it; renewal SHALL be a
deliberate bump of that date followed by re-issuance of every leaf.

#### Scenario: CA stable across runs
- **WHEN** the certs playbook runs twice without changing
  `ca_not_after`
- **THEN** the same CA certificate remains on the CA host and in every
  trust store

### Requirement: Signing on the CA host
Every leaf certificate SHALL be signed on the CA host by a task running
as the `ca_local` user, from CSRs generated on the leaf's own host and
transported through the control node — CSRs and signed certs are public
material and MAY transit the control node; keys SHALL not.

#### Scenario: CSR round-trip
- **WHEN** a TLS host's CSR is generated
- **THEN** it is copied to the CA host, signed there as `ca_local`, and
  the resulting certificate is fetched back for distribution — with the
  private key remaining only on the originating host

### Requirement: Managed-host trust
The CA certificate SHALL be installed on every managed host (including
the CA host) under `/usr/local/share/ca-certificates/` followed by
`update-ca-certificates`, so all OS-level TLS on the hosts — including
service-to-service calls — validates against `ca_local`.

#### Scenario: Internal TLS validates against CA
- **WHEN** the certs playbook completes
- **THEN** every managed host's system trust store contains
  `ca_local.crt` and a TLS client on a host validates a stack endpoint
  without a per-endpoint exception

### Requirement: Documented user trust
The README SHALL document importing `ca_local.crt` into the user's
browser or OS trust store as a one-time step that replaces per
`host:port` certificate exceptions for all stack endpoints.

#### Scenario: One import covers all endpoints
- **WHEN** a user has imported `ca_local.crt` into their trust store
- **THEN** the frontend endpoint and the signaling endpoint both
  validate without separate certificate exceptions
