# Spec Delta

## MODIFIED Requirements

### Requirement: Public key resolution by application and key id

Given `application_id` and `public_key_id` params, the endpoint SHALL
return the stored public key material for the enabled
`StreamServerPublicKey` record whose id equals `public_key_id` and whose
`application_id` equals `application_id`, as a JSON body containing
`application_id`, `public_key_id`, `key`, and `algorithm` — the
algorithm tells the stream server which JWT `alg` the key enforces.
Missing or malformed params SHALL be rejected with 400.

#### Scenario: Key returned

- **WHEN** an authorized stream server requests a key for an assigned
  application and an enabled key id belonging to that application
- **THEN** the response is 200 with `application_id`, `public_key_id`,
  the stored `key` material, and the key's `algorithm`

#### Scenario: Malformed params rejected

- **WHEN** `application_id` or `public_key_id` is missing or not a UUID
- **THEN** the response is 400
