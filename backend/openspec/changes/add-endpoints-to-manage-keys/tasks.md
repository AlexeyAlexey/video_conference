# Tasks

## 1. Application-scoped key lookup

- [ ] 1.1 Add `Applications.get_stream_server_public_key(application_id, key_id)` returning `{:ok, key}` / `{:error, :not_found}`, filtering on `application_id` and `is_nil(deleted_at)`; verify with context tests covering hit, missing id, soft-deleted id, and foreign-application id.

## 2. Public key management endpoints

- [ ] 2.1 Create `VideoConferenceWeb.StreamServerAdminPortal.Applications.PublicKeysController` with `index`, `add`, `enable`, `disable`, `remove`, `rename`, and `change_description` actions; every action resolves the application via `Applications.authenticated_application/1`, `key_id` actions fetch through the scoped lookup from task 1, `add` maps `public_key` to the `key` attr and injects `application_id` from the credential, errors render `%{errors: %{detail: ...}}` (400 malformed/missing params, 401 wrong credential type, 404 unknown/foreign/removed key, 422 changeset errors); verify controller tests cover happy paths and every error branch.
- [ ] 2.2 Add routes inside the existing `scope "/api/application"` in the portal router — `get "/public-keys"` and `post "/public-keys/<op>"` for the six ops; verify with route tests that requests reach the actions (public URL `/stream-server-admin/api/application/public-keys/...` — no LiveView mirror routes needed).
- [ ] 2.3 Cover the cross-cutting cases in controller tests: `ssak_` credential rejected with 401, `aak_` on a disabled application rejected with 401, `add` idempotent hit returns the existing `key_id` with no second event, enable/disable/remove append their events with incremented `lock_version`, redundant enable/disable still returns 200, empty `name`/`description` clears the field to null; verify each scenario passes.

## 3. Verification

- [ ] 3.1 Run `dotenv -e .env.test mix precommit` and fix any failures; verify compile (warnings as errors), format, and the full suite pass.
