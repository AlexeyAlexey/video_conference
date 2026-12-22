# Spec Delta

## ADDED Requirements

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

## MODIFIED Requirements

### Requirement: Documented renewal
The README SHALL document that renewing the short-lived media cert means
re-running the certs playbook followed by affected app playbooks/restarts —
including restarting `stream_server` and refreshing its `cert_hash` record
in the backend admin data; no automatic renewal is required.

#### Scenario: Operator renews cert
- **WHEN** the media cert nears expiry
- **THEN** following the README procedure regenerates and redistributes it
  and brings stream_server's cert hash record back in sync
