# Spec Delta

## MODIFIED Requirements

### Requirement: Signing on the CA host
Every leaf certificate SHALL be generated and signed on the CA host by
tasks running as the `ca_local` user: leaf keys and CSRs live under the
`ca_local` user's home alongside the CA material, and signed leaves plus
their keys are distributed from there to the hosts of each slot. CSRs and
signed certs are public material; leaf private keys MAY transit the
control node during distribution but SHALL exist persistently only on
the CA host and on hosts serving the slot.

#### Scenario: Leaf round-trip through the CA host
- **WHEN** a slot's leaf is issued
- **THEN** its key and CSR are created on the CA host as `ca_local`,
  signed there by the `ca_local` CA, and the resulting key+certificate
  pair is delivered to every host in that slot's group
