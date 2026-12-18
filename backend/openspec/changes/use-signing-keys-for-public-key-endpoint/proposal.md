# Proposal

## Why

Join tokens are now portal-signed: `connection-credentials` mints JWTs
with `kid` set to a portal-global `SigningKey` record id. The public-key
endpoint stream servers use to resolve a `kid` still looks up
per-application `StreamServerPublicKey` records keyed by
`<application_id>/<key_id>` — a lookup portal-signed `kid`s can never
satisfy. Repointing the endpoint at the signing-keys registry gives
stream servers a way to fetch the public half that verifies the tokens
the portal now issues.

## What Changes

- `GET /stream-server-admin/api/stream-server/public-key` resolves
  `public_key_id` against the portal-global signing-keys registry
  instead of per-application `StreamServerPublicKey` records.
- **BREAKING** the `application_id` request parameter is removed; only
  `public_key_id` is accepted.
- **BREAKING** the response drops `application_id`; it returns
  `public_key_id`, `key`, and `algorithm`.
- **BREAKING** the assignment-scoped authorization goes away: any
  enabled `ssak_` credential may fetch any key's public half. `ssak_`-only
  authentication is unchanged.
- A key is served only when it exists, is enabled, and is not
  soft-deleted — disabled and deleted keys are indistinguishable from
  missing ones (404).

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `stream-server-api`: public-key resolution moves from
  per-application `StreamServerPublicKey` records (params
  `application_id` + `public_key_id`, response carrying
  `application_id`, assignment-scoped authorization) to portal-global
  `SigningKey` records (param `public_key_id`, response without
  `application_id`, no application scoping).

## Impact

- `PublicKeyController.show/2` — drops `application_id` validation, the
  enabled-application check, and the assignment check; fetches from the
  signing-keys registry.
- `SigningKeys` — needs a non-raising enabled+live lookup for the
  controller's `with` chain (`get_signing_key!/1` raises).
- `public_key_controller_test.exs` — rewritten for the new
  param/auth/not-found matrix.
- README route table — the endpoint's parameter line updated.
- Out of scope: `phone_call` tokens still carry composite
  `<app_id>/<key_id>` kids resolved against
  `stream_server_public_keys` — their stream-server verification is a
  separate problem. The now write-only `stream_server_public_keys`
  machinery (`/api/application/public-keys/*` API, admin page, publish
  client, `init.admin.signing_key` task) is untouched.
