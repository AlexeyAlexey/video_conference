# Spec Delta

## REMOVED Requirements

### Requirement: Connection info endpoint accepts application credentials only

**Reason**: The `connection-info` endpoint is deleted — superseded by
`connection-credentials`, which returns the resolved server plus a
signed join token. Applications no longer need a URL-only resolution
endpoint.
**Migration**: Use `POST /stream-server-admin/api/application/connection-credentials`;
`aak_` credentials authenticate there identically.

### Requirement: Disabled application rejected

**Reason**: The `connection-info` endpoint is deleted; disabled
applications are still rejected during authentication on the surviving
`aak_` endpoints (`connection-credentials`, `available-countries`).
**Migration**: None — authentication behavior is unchanged on the
endpoints that remain.

### Requirement: Unsatisfiable country fails the request

**Reason**: The `connection-info` endpoint is deleted. The same
unsatisfiable-country rule still governs `connection-credentials`.
**Migration**: `POST /connection-credentials` returns the same 422
contract naming unsatisfiable country codes.

### Requirement: Connection info response

**Reason**: The `connection-info` endpoint is deleted. The resolved
`url`/`cert_hash` data is carried by the `uri`/`cert_hash` fields of
`connection-credentials` entries instead.
**Migration**: Read `uri` (URL with the join token embedded) and
`cert_hash` from `connection-credentials` responses.

### Requirement: Keys request validation

**Reason**: The `connection-info` endpoint is deleted; its
`{key, country_code}` validation no longer applies.
**Migration**: `connection-credentials` validates its own
`{key, country_code, stream_type}` entries plus `participant_id`.

### Requirement: Same key and country converge on one server

**Reason**: The `connection-info` endpoint is deleted. Identical
rendezvous convergence still applies to `connection-credentials`
resolution.
**Migration**: None — `connection-credentials` preserves the same
selection semantics.

### Requirement: Deterministic selection per key

**Reason**: The `connection-info` endpoint is deleted. Stateless
rendezvous selection still applies inside `connection-credentials`.
**Migration**: None — `connection-credentials` preserves the same
selection semantics.

### Requirement: Wildcard country resolves against the full assigned pool

**Reason**: The `connection-info` endpoint is deleted. The `"any"`
wildcard still resolves against the full assigned pool in
`connection-credentials`.
**Migration**: None — `connection-credentials` preserves the same
wildcard semantics.
