# Spec Delta

## MODIFIED Requirements

### Requirement: Documented renewal
The README SHALL document that renewing the short-lived media cert means
re-running the certs playbook followed by affected app playbooks/restarts —
including restarting `stream_server`, restarting `signaling_server`, and
refreshing stream_server's `cert_hash` record in the backend admin data;
no automatic renewal is required.

#### Scenario: Operator renews cert
- **WHEN** the media cert nears expiry
- **THEN** following the README procedure regenerates and redistributes it,
  brings stream_server's cert hash record back in sync, and restarts the
  TLS-terminating app services (including `signaling_server`) so they pick
  up the new cert

## ADDED Requirements

### Requirement: Signaling server cert distribution
The shared media certificate and private key SHALL be delivered to the
signaling_server slot's host under `/etc/ssl/certs/` and
`/etc/ssl/private/` respectively, because the app terminates TLS in-app
with no reverse proxy in front of it.

#### Scenario: Key delivered to signaling host
- **WHEN** the certs playbook runs
- **THEN** the signaling_server host receives `server.crt` and `server.key`
  owned `root:ssl-cert`, and the `signaling_server` user can read the key
  through its `ssl-cert` group membership
