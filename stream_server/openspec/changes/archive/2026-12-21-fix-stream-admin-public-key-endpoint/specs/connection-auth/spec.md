# Spec Delta

## MODIFIED Requirements

### Requirement: Fetch public keys from the stream server admin portal
The system SHALL request the public key from the admin portal's public
stream-server endpoint —
`GET /stream-server-admin/api/public/stream-server/public-key` —
passing the public key id as the `id` query parameter. The request
carries no credential header; the endpoint is unauthenticated. The
response's `key` and `algorithm` fields SHALL be used for signature
verification.

#### Scenario: successful fetch returns key material
- **WHEN** the portal responds 200 with a `key` and `algorithm` for
  the requested `id`
- **THEN** the system uses that key material and algorithm to verify
  the token

#### Scenario: request carries no credential
- **WHEN** the system requests a public key from the portal
- **THEN** the request includes no `X-API-Key` or other credential
  header

#### Scenario: portal error rejects the connection
- **WHEN** the portal responds with a non-200 status or is
  unreachable
- **THEN** the connection is rejected

## REMOVED Requirements

### Requirement: Source the stream server API key from a reload-free location
**Reason**: The portal's public-key endpoint moved to a public scope
with no API-key authentication; the `X-API-Key` header is ignored, so
no credential needs to be sourced at all.
**Migration**: Remove `STREAM_ADMIN_API_KEY` and
`STREAM_ADMIN_API_KEY_FILE` from the environment; no replacement is
required.
