# Spec Delta

## ADDED Requirements

### Requirement: Public key endpoint is publicly accessible

The public key endpoint SHALL be reachable without credentials — no
`X-API-Key` header is required. Any `X-API-Key` header sent SHALL be
ignored: a request carrying a malformed or invalid secret receives the
same response as one carrying none.

#### Scenario: Unauthenticated request succeeds

- **WHEN** a request to the public key endpoint presents no credentials
  and names an enabled, non-deleted signing key by its record id
- **THEN** the response is 200 with the key's public material

#### Scenario: X-API-Key header ignored

- **WHEN** a request to the public key endpoint presents a malformed or
  invalid `X-API-Key` secret
- **THEN** the request is processed as if no header had been sent

## MODIFIED Requirements

### Requirement: API key authentication via X-API-Key

Requests to authenticated endpoints of the signaling server API SHALL
present an API key secret in the `X-API-Key` header — the public key
endpoint is exempt and requires no credentials. The system SHALL
dispatch on the secret's `env_prefix` to select the credential table
(`"sigak"` for signaling server API keys, `"saak"` for application API
keys), look the credential up by its stored `prefix`, verify the
presented secret against the stored hash, and require the credential to
be enabled. For an `saak_` credential the lookup SHALL also require the
credential's owning application to be enabled; a key on a disabled
application SHALL be indistinguishable from an unknown prefix. Requests
failing any of these steps SHALL be rejected with 401 and a JSON error
body.

#### Scenario: Valid enabled credential authenticates

- **WHEN** a request to an authenticated endpoint presents an
  `X-API-Key` secret whose prefix matches an enabled signaling server
  or application API key and whose secret verifies
- **THEN** the request is authenticated as that credential's signaling
  server or application

#### Scenario: Application credential authenticates as the application

- **WHEN** a request to an authenticated endpoint presents an
  `X-API-Key` secret whose `saak` prefix matches an enabled application
  API key and whose secret verifies
- **THEN** the request is authenticated as that key's application

#### Scenario: Application credential on a disabled application rejected

- **WHEN** a request to an authenticated endpoint presents a valid
  `saak_` secret whose owning application is disabled
- **THEN** the request is rejected with 401, indistinguishable from an
  unknown prefix

#### Scenario: Missing or malformed header

- **WHEN** a request to an authenticated endpoint has no `X-API-Key`
  header or a secret that does not match the `env_prefix <> "_" <>
  prefix_id <> "_" <> random` structure
- **THEN** the request is rejected with 401

#### Scenario: Unknown prefix rejected

- **WHEN** a request to an authenticated endpoint presents a secret
  whose `env_prefix <> "_" <> prefix_id` prefix matches no stored
  credential
- **THEN** the request is rejected with 401

#### Scenario: Wrong secret rejected

- **WHEN** a request to an authenticated endpoint presents a secret
  whose prefix matches a stored credential but whose secret fails hash
  verification
- **THEN** the request is rejected with 401

#### Scenario: Disabled credential rejected

- **WHEN** a request to an authenticated endpoint presents a valid
  secret for a credential whose `enabled` flag is false
- **THEN** the request is rejected with 401

#### Scenario: Unrecognized env_prefix rejected

- **WHEN** a request to an authenticated endpoint presents a secret
  with an `env_prefix` other than `sigak` or `saak`
- **THEN** the request is rejected with 401

#### Scenario: Failures are indistinguishable

- **WHEN** a request to an authenticated endpoint is rejected for a
  missing header, a malformed secret, an unknown prefix, a disabled
  credential, a credential on a disabled application, or a wrong secret
- **THEN** every rejection returns the same 401 status and JSON error
  body, so the failure reason cannot be distinguished

### Requirement: Public key resolution by key id

Given an `id` param, the endpoint SHALL return the stored public key
material for the enabled, non-deleted signing key record whose id
equals `id`, as a JSON body containing `id`, `key`, and `algorithm` —
the algorithm tells the signaling server which JWT `alg` the key
enforces. A missing or malformed `id` SHALL be rejected with 400.

#### Scenario: Key returned

- **WHEN** a caller requests an enabled, non-deleted signing key by its
  record id
- **THEN** the response is 200 with `id`, the stored `key` material,
  and the key's `algorithm`

#### Scenario: Malformed param rejected

- **WHEN** `id` is missing or not a UUID
- **THEN** the response is 400

### Requirement: Key not-found semantics

The endpoint SHALL respond 404 when the requested key does not exist,
is disabled, or is soft-deleted. Disabled and deleted keys SHALL be
indistinguishable from missing ones.

#### Scenario: Unknown key id

- **WHEN** a request names an `id` that does not exist
- **THEN** the response is 404

#### Scenario: Disabled or deleted key

- **WHEN** a request names a disabled or soft-deleted key
- **THEN** the response is 404

## REMOVED Requirements

### Requirement: Public key endpoint accepts signaling server credentials only

**Reason**: Public key material is public by design — it exists so any
party can verify join JWTs. Gating it behind `sigak_` credentials added
credential management for no security benefit.
**Migration**: Callers use `GET
/signaling-server-admin/api/public/signaling-server/public-key` with
no credentials; an `X-API-Key` header may be dropped or left in place
(it is ignored).
