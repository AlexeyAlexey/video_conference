# Tasks

## 1. `country` on phone calls

- [x] 1.1 Add a migration that rebuilds `phone_calls` with `country :string, null: false` (no DB default): create `phone_calls_new` (`id`, `called_at`, `country`), `INSERT ... SELECT id, called_at, 'us'`, drop `phone_calls`, rename, recreate the `called_at` index. Verify `mix ecto.migrate` succeeds against a DB holding existing `phone_calls`/`phone_call_participants` rows and the column rejects `NULL`.
- [x] 1.2 Add `field :country, :string, default: "us"` to `PhoneCall` and cast it in the changeset; let `PhoneCalls.call_to/1` accept `country` in attrs. Verify with a context test: a call created without `country` stores `"us"`, and an explicit `country` attr is persisted.

## 2. Phone-call credentials via portal resolution

- [x] 2.1 Change the `connection_type: "phone_call"` head of `ConnectionCredentials.for/1` to take required `uri:`, `cert_hash:`, and `signing_parameters:` keywords (same shape as the `conference` head), forward `signing_parameters` to `AuthToken.generate_token/2`, and keep claims identical (`room_id`, `participant_id`, `host`, `stream_type`, `custom_params` with `from_host_id`/`to_host_id`). Delete the env-config helpers (`uri/0`, `host/0`, `port/0`, `stream_server_hash/0`) and the single-arg `switchboard_auth_token/1`. Verify the updated `connection_credentials_test` phone-call cases assert URIs on the resolved url, `nil` cert hash, `kid` in the JWT header, and unchanged room/custom_params claims.
- [x] 2.2 In `PhoneCalls.connection_credentials/1`, after `fetch_or_create_call` add `self_credential()` / `self_signing_parameters()` / `connection_info(host, secret, keys)` / `build_credentials` helpers mirroring `SharedLinks.ConnectionCredentials`, with `keys = [%{key: "#{phone_call.id}/#{type}", country_code: phone_call.country}]`; map missing self app/credential/signing key/decrypt/transport failures to `{:error, :service_unavailable}` (logged) and remote 422 to its detail. Verify with `phone_calls_test`: happy-path tokens verify against the signing key's public half and carry `kid`; `outcome` and `income` URIs point at the same server per type; each failure mode returns `:service_unavailable`; a 422 surfaces the remote detail.
- [x] 2.3 Add a final catch-all clause to both `PhoneChannel.handle_in` heads (`"call"` and `"income_call"`) mapping any remaining `{:error, _}` to `{:reply, {:error, "service_unavailable"}, socket}`. Verify channel tests cover the service-unavailable reply for both directions and the existing `call_not_found`/self-call behavior still replies as before.

## 3. Retire the config-key machinery

- [x] 3.1 Delete `AuthToken.generate_token/1`, `private_signer/0`, `private_key/0`, `HostPublicKey`, `ConnectionCredentials.get_public_key_by_host/1`, and the host-string clause of `AuthTokenTestHelper.parse_token`/`parse_and_decode_token_from_uri` (make the signing-key map the only verification path). Verify `mix compile` is clean and `auth_token_test`/`connection_credentials_test` pass using signing-key verification.
- [x] 3.2 Remove the env vars and config: `TELEPHONE_SWITCHBOARD_PRIVET_KEY` (and its `raise`), `HTTP3_SERVER_HOST`, `HTTP3_SERVER_PORT`, `HTTP3_SERVER_CERT_HASH`, plus the `:telephone_switchboard` and `:stream_server` config blocks in `config/runtime.exs` (prod and dev sections), `config/dev.exs`, `config/test.exs`, `config/prod.exs`, and `.env.example`. Verify `dotenv -e .env.test mix test` passes with the vars unset.

## 4. Integration check

- [x] 4.1 Run `dotenv -e .env.test mix precommit` and fix any fallout (unused aliases, stale references to the deleted helpers/vars). Verify the whole suite is green.

## Workflow follow-up

- Archive the change after the project's review requirements are satisfied.
- Verify the archived result.
