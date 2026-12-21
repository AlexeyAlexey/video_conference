# Spec Delta

## MODIFIED Requirements

### Requirement: Fetch public keys from the signaling server admin portal
The system SHALL request the public key from the admin portal's public
signaling-server public-key endpoint, passing the public key id as the
`id` query parameter and sending no authentication header — the endpoint
is unauthenticated. The response's `key` and `algorithm` fields SHALL be
used for signature verification.

#### Scenario: successful fetch returns key material
- **WHEN** the portal responds 200 with a `key` and `algorithm` for
  the requested `id`
- **THEN** the system uses that key material and algorithm to verify
  the token

#### Scenario: portal error rejects the join
- **WHEN** the portal responds with a non-200 status or is
  unreachable
- **THEN** the join is rejected

## REMOVED Requirements

### Requirement: Connection configuration is required at boot
**Reason**: The portal's public-key endpoint moved to a public scope
with no API-key authentication; `SIGNALING_ADMIN_API_KEY` is no longer a
required boot variable, and the endpoint ignores `X-API-Key`.
**Migration**: Remove `SIGNALING_ADMIN_API_KEY` from the environment;
no replacement is required.

## ADDED Requirements

### Requirement: Portal connection configuration is required at boot
The system SHALL require `SIGNALING_ADMIN_URL` and
`SIGNALING_SERVER_HOST` to be set; a missing or empty value at boot
SHALL prevent startup. The admin URL locates the portal that serves
public keys, and the server host is the value join tokens' `host` claim
is checked against.

#### Scenario: missing admin URL prevents startup
- **WHEN** `SIGNALING_ADMIN_URL` is unset or empty at boot
- **THEN** the application fails to start

#### Scenario: missing server host prevents startup
- **WHEN** `SIGNALING_SERVER_HOST` is unset or empty at boot
- **THEN** the application fails to start
