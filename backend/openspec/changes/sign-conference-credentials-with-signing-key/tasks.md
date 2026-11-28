# Tasks

## 1. StreamService signing parameters

- [ ] 1.1 Add `StreamService.decrypt_signing_key/1` (twin of `decrypt_api_key/1`) and `StreamService.self_signing_parameters/0` — app-driven query for the enabled `self` app left-joining its enabled, published (`key_id` present), non-deleted signing keys ordered by `inserted_at` asc, `limit 1`; returns `{:ok, %{key_id, private_key, algorithm}}`, `{:error, :no_self_app}`, or `{:error, :no_enabled_signing_key}` (no enabled published key or decrypt failure). Verify with context tests covering: first-by-`inserted_at` selection, skipped disabled/unpublished/deleted keys, no self app, no enabled published key, undecryptable ciphertext.

## 2. Parameterized token signing

- [ ] 2.1 Add `AuthToken.generate_token/2` accepting `%{key_id:, private_key:, algorithm:}` — `Joken.Signer.create(algorithm, %{"pem" => private_key}, %{"kid" => key_id})`; keep `generate_token/1` unchanged for the `phone_call` path. Verify with a test that decodes the JWT header (`kid` present, `alg` matches) and verifies the signature against the key's public half, including at least one non-RS256 algorithm.
- [ ] 2.2 Update `AuthTokenTestHelper` so conference-token verification can use a supplied/signing-key public key and expose the decoded `kid`; verify existing helper-based tests still compile and pass for the `phone_call` path.

## 3. Conference credentials wiring

- [ ] 3.1 Add required `signing_parameters:` keyword to the `connection_type: "conference"` clause of `ConnectionCredentials.for/1` and forward it to token generation; verify conference-clause tests produce tokens carrying the expected `kid`.
- [ ] 3.2 In `SharedLinks.ConnectionCredentials.provide_credentials/1`, fetch `StreamService.self_signing_parameters/0` alongside `self_credential/0`, map any error to `{:error, :service_unavailable}` (logged, same as `self_credential`), and pass the params into `ConnectionCredentials.for/1`. Verify with tests: happy path issues `kid`-carrying tokens, and missing self app / missing enabled signing key / decrypt failure each reject the request with 503.

## Workflow follow-up

- Archive the change after the project's review requirements are satisfied.
- Verify the archived result.
