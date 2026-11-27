# Tasks

## 1. Portal `keys`-based resolution (application-connection-info)

- [x] 1.1 Change `Applications.connection_info/1` and `Applications.ConnectionInfo` to take a `keys` list of `%{key, country_code}` entries and resolve each entry by rendezvous-selecting over that entry's requested-country pool (`argmax hash(key <> ":" <> server.id)`, ignoring `load`, stateless); verify unit tests for same-key same-server reuse, different-key spread, only-affected-keys remapping on pool change, per-entry country pools, and 422 naming unsatisfiable codes
- [x] 1.2 Change the route to `post "/connection-info"` and rework `ConnectionInfoController.show` to validate the JSON body — `keys` list of 1–4 entries, each with non-empty `key` and alpha-2 `country_code` → 400 — and respond entries echoing `key` with `country_code`, `url`, optional `cert_hash`; verify request tests for each 400 case, keyed 200 pinned response, `ssak_` still 401, and `cert_hash` omission

## 2. Stream service `self` flag and client `keys` call (stream-service)

- [x] 2.1 Migration adds `stream_service_apps.self` boolean default `false` with a partial unique index on `self` where `deleted_at IS NULL`; verify `mix ecto.migrate` succeeds and a second `self` row is rejected at the index
- [x] 2.2 Add `self` to `StreamServiceApp` schema plus changeset/context operations to mark and unmark an app `self` (lock_version-guarded, "only one self app" error); verify tests for second-self rejection, unmark freeing the flag, and soft-delete freeing it
- [x] 2.3 Add `StreamService.self_credential/0` returning `{:ok, host, decrypted_secret}` of the self app's enabled API key or `{:error, :no_self_app | :no_enabled_api_key}`; verify both success and each failure path in tests
- [x] 2.4 Expose a per-row `self` toggle and marker on `/admin/stream-service/apps`; verify with a LiveView test that toggling marks/unmarks and a second-app attempt surfaces the error
- [x] 2.5 Change `StreamService.RestAPI.connection_info/3` to POST `%{keys: keys}` to the remote `connection-info` endpoint; verify with the Req plug stub that the JSON body carries the `keys` list and `X-API-Key` header
- [x] 2.6 Migration adds `stream_service_apps.enabled` boolean default `false`; add `enabled` to the schema plus `enabled_changeset`, `StreamService.enable_app/1`/`disable_app/1`, and a per-row `enabled` checkbox on the apps page — remove `delete_app/1`/`delete_changeset` and the delete UI entirely since apps cannot be removed; verify tests for default-false create, enable/disable writes, stale-copy lock_version errors, checkbox toggling, and no rendered delete control

## 3. Conference credential resolution (conference-credentials)

- [x] 3.1 Change the `conference` head of `ConnectionCredentials.for/1` to build `switchboard_{type}_uri` from a resolved `url` input and emit a given `cert_hash` (allowing `nil`), keeping the JWT `room_id` claim as `conference/#{type}/#{link_id}` and leaving the `phone_call` head on the existing env config; verify updated `connection_credentials_test` cases assert URIs on the resolved URL, `nil` cert hash, and room claims in the existing format
- [x] 3.2 Rework `SharedLinks.provide_credentials` to resolve once per request — `keys = for type <- stream_types, do: %{key: "#{link_id}/#{type}", country_code: country}` via `StreamService.self_credential()` and `RestAPI.connection_info(host, secret, keys)` — mapping each type's URI/cert_hash to its key's entry, and resolving `country` from the shared link's settings through a small seam that defaults to `"us"` (link-level settings are out of scope); verify context tests (Req plug stub) for per-type URL mapping, per-type key pinning, the `"us"` default, and error propagation
- [x] 3.3 Add a `:service_unavailable` clause to `FallbackController` mapping to 503 and map resolution failures in `SharedLinks`: remote 422 → `{:error, "..."}` (422 path), no self app/key, remote errors, transport failures → `:service_unavailable`; verify each mapping in tests
- [x] 3.4 Verify in `SharedLinkPublicController.conference_credentials` request tests that no `country` param is needed: default resolution resolves `"us"`, remote 422 → 422, missing self app → 503, `cert_hash` null in response, and the room claim stays `conference/#{type}/#{link_id}`

## 4. Documentation and verification

- [x] 4.1 Document operator setup in README: register the application in `/stream-server-admin`, assign country-tagged servers, mint an `aak_` key, create the stream service app in `/admin/stream-service/apps` with the same UUID and this deployment's base URL, mark it `self`, and paste the `aak_` secret into its API keys; note `HTTP3_SERVER_*` now serves only the phone-call flow; verify the documented steps match the implementation
- [x] 4.2 Run `dotenv -e .env.test mix precommit` and verify it finishes clean

## Workflow follow-up

- Archive the change after the project's review requirements are satisfied.
- Verify the archived result.
