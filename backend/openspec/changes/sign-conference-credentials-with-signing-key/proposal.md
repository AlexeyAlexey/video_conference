# Proposal

## Why

Conference credentials issue `auth_token` JWTs signed by a single private
key from application config, with a hardcoded `RS256` algorithm and no
`kid` header. The stream server verifies tokens via per-application public
keys tracked in the stream server admin portal, addressed by key id —
without a `kid`, published signing keys cannot be used or rotated.

## What Changes

- Conference credential tokens are signed with the self stream service
  app's first enabled signing key (ordered by `inserted_at`): the JWT
  `kid` header is `application_id/key_id` — the app's `id` followed by
  the key's `key_id` — its decrypted `private_key`
  signs, and its `algorithm` replaces the hardcoded `RS256`.
- The `StreamService` context gains a way to resolve the self app's
  signing parameters — first enabled signing key by `inserted_at`,
  private key decrypted — and a private-key decrypt helper. The resolved
  parameters include the app's `id`, so the JWT `kid` header encodes
  `application_id/key_id` and the hardcoded `host` claim is dropped.
- `TelephoneSwitchboard.ConnectionCredentials.for/1` (conference clause)
  accepts `signing_parameters:` carrying `key_id`, `private_key`, and
  `algorithm`; `TelephoneSwitchboard.AuthToken` signs with them.
- A missing self app, missing enabled signing key, or failed decrypt
  fails the credentials request as `:service_unavailable` (503), same as
  a missing self credential today.
- The `phone_call` credential path is unchanged — it keeps the
  config-key signer.

## Capabilities

### New Capabilities

- None

### Modified Capabilities

- `conference-credentials`: tokens issued for shared-link conferences are
  signed with the self app's first enabled signing key — `key_id` in the
  JWT `kid` header, the key's `algorithm` — and absence of a resolvable
  signing key fails the request with 503.
- `stream-service`: the context resolves the self app's signing
  parameters — the first enabled signing key by `inserted_at` with its
  `key_id`, decrypted `private_key`, and `algorithm`.

## Impact

- `lib/video_conference/admin_portal/stream_service.ex` — new
  self-signing-parameters query and signing-key decrypt function.
- `lib/video_conference/telephone_switchboard/shared_links/connection_credentials.ex`
  — fetch signing parameters, pass them into `ConnectionCredentials.for/1`.
- `lib/video_conference/telephone_switchboard/connection_credentials.ex`
  — conference clause takes `signing_parameters:`.
- `lib/video_conference/telephone_switchboard/auth_token.ex` — signing
  parameterized by `algorithm`, PEM private key, and `kid` header.
- Tests — token verification helpers must use the signing key's public
  key and assert the `kid` header.
