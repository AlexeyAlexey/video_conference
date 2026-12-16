# Tasks

## 1. Context plumbing

- [x] 1.1 Add `SigningKeys.first_enabled_signing_key/0` (first `enabled` non-deleted key ordered by `inserted_at`) and a `decrypt_signing_key/1` helper wrapping `KeyEncryption.decrypt/1` (`{:ok, pem}` or `:error`); verify with a context test covering no key, disabled-only keys, ordering, and decrypt failure
- [x] 1.2 Add `Applications.get_api_key_by_prefix(prefix, :application_enabled)` (joins `application`, requires `a.enabled`) and switch `SignalingServerAdminPortal.ApiKeyAuth`'s `"saak"` branch to it; verify the `api_key_auth_test.exs` gains a disabled-application case asserting a 401 indistinguishable from an unknown prefix
- [x] 1.3 Add `Applications.authenticated_application/1` mirroring the stream portal (`{:application, %ApiKey{}}` → `{:ok, app}` when enabled, `{:error, :not_found}` otherwise, `{:error, :unauthorized}` for other credential shapes); verify with a context test
- [x] 1.4 Add `Applications.signaling_servers(application_id:, country_codes:)` returning assigned `SignalingServer`s grouped by `country` (`[]`/`nil` codes = every assigned server); verify with a context test covering filtering and the empty pool
- [x] 1.5 Add `SignalingServerAdminPortal.AuthToken` signing JWTs from a `%SigningKey{}` + decrypted PEM via `Joken.Signer.create(algorithm, %{"pem" => pem}, %{"kid" => key.id})`, with explicitly built claims (`topic_prefix`, `topic_postfix`, `shared_link_id`, `participant_id`, `application_id`, `host`, `exp`); verify with a test decoding the token (kid, alg, and every claim, including a caller-supplied `exp` overriding the Joken default)

## 2. Connection credentials resolver

- [x] 2.1 Implement `SignalingServerAdminPortal.Applications.SharedLinkConnectionCredentials.execute/1` — normalize `country_code` (downcase; `~r/^[a-z]{2}$/i` or `"any"`), validate `shared_link_id` (binary, 1..64 chars) and `participant_id` (integer), resolve the country pool (`"any"` widens to the whole assigned pool per `put_any_pool`), rendezvous-select by `channel_name/application_id/shared_link_id` (`Enum.max_by` on `sha256(key <> ":" <> server.id)`), build `uri` (`socket_scheme` app config whitelisted `ws`/`wss`, default `wss`), `topic`, and JWT; return `{:error, :unprocessable_entity, code}` for an unsatisfiable country and `{:error, :service_unavailable}` for no usable signing key; verify with a context test covering determinism, `"any"`, scheme default and `"ws"` override, per-participant convergence, and each error
- [x] 2.2 Add `Applications.shared_link_connection_credentials(application_id:, country_code:, shared_link_id:, participant_id:, exp:)` delegating to `SharedLinkConnectionCredentials.execute/1`; verify through the same context test
- [x] 2.3 Wire `socket_scheme` under `config :video_conference, :signaling_server_admin_portal` (`SIGNALING_SERVER_SOCKET_SCHEME` env, default `wss`) in `runtime.exs`/`config.exs` as fits the existing env-config convention, and document the variable in `.env.example`; verify the resolver reads it via a test that sets the config to `ws` and asserts the `uri` scheme

## 3. Endpoint

- [x] 3.1 Add `SharedLinkConnectionCredentialsValidations.validate/1` (structural check: `country_code` string, `shared_link_id` non-empty string ≤64 chars, `participant_id` integer), `SharedLinkConnectionCredentialsJSON` (`{uri, topic, token, country_code}`), and `SharedLinkConnectionCredentialsErrorJSON` (`error/1` + `status/1` mapping `:unsupported_channel` → 422, `{:unprocessable_entity, code}` → 422 with the code in the detail, `:service_unavailable` → 503); verify via the controller test below
- [x] 3.2 Add `SharedLinkConnectionCredentialsController.show/2` — `with` pipeline: `Applications.authenticated_application/1` → `channel_name == "shared_link_conference"` guard (else `:unsupported_channel`) → `SharedLinkConnectionCredentialsValidations.validate/1` → `Applications.shared_link_connection_credentials(..., exp: System.system_time(:second) + @default_token_ttl)` with `@default_token_ttl 3600`; `else` hands errors to an `error/2` helper as in `ConnectionInfoController`; wire `post "/shared-link-connection-credentials", SharedLinkConnectionCredentialsController, :show` inside a new `scope "/api/application", VideoConferenceWeb.SignalingServerAdminPortal.Applications` piped through `[:api, ApiKeyAuth]`
- [x] 3.3 Add `shared_link_connection_credentials_controller_test.exs` covering: happy path (exact response shape + decodable JWT), `sigak_` credential → 401, disabled application → 401, wrong `channel_name` → 422, malformed body → 400, oversized `shared_link_id` → 400, unsatisfiable country → 422, `"any"` → 200, no usable signing key → 503

## 4. Documentation

- [x] 4.1 Add a "Signaling server admin portal" section to `README.md` documenting the mount path, `saak_`/`sigak_` credential model, and a JSON API table row for `POST /signaling-server-admin/api/application/shared-link-connection-credentials` (params, response fields, error statuses), including the note that `shared_link_id` is embedded verbatim in `topic` and JWT claims so it must not carry sensitive information; verify the documented `curl` example matches the implemented contract

## 5. Final verification

- [x] 5.1 Run `dotenv -e .env.test mix precommit` and fix any failures; verify `openspec validate signaling-connection-credentials --strict` is clean
