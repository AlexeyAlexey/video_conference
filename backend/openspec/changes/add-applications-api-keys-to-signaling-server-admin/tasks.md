# Tasks

## 1. Data layer

- [x] 1.1 Create the `create_application_api_keys` migration in `priv/signaling_server_admin_portal_repo/migrations/` (binary_id PK, `application_id` references `applications` `on_delete: :delete_all`, `name`, `prefix`, `hashed_api_key`, `description`, `enabled`, `lock_version`, timestamps; unique indexes on `prefix` and `(application_id, hashed_api_key)`) and verify `dotenv -e .env.test mix test` setup migrates the table cleanly
- [x] 1.2 Add `SignalingServerAdminPortal.Applications.ApiKey` schema mirroring `SignalingServers.ApiKey` (`belongs_to :application`, `changeset/2` + `name_changeset`/`description_changeset`/`enabled_changeset` with `optimistic_lock(:lock_version)`) and verify schema tests cover required fields, unique prefix/hash constraints, and non-unique names
- [x] 1.3 Extend the `Applications` context with `list_api_keys/1`, `get_api_key!/1`, `get_api_key_by_prefix/1`, `create_api_key/1` (generates a `"saak"` secret via `ApiKeySecret`, returns `plaintext_key` once), `rename_api_key/2`, `edit_api_key_description/2`, `enable_api_key/1`, `disable_api_key/1`, `change_api_key/2`, and a `:search` option on `list_applications/1`; verify context tests cover one-time plaintext, hash-only storage, prefix lookup, stale `lock_version` failures, and name search

## 2. X-API-Key authentication

- [x] 2.1 Add a `"saak"` branch to `ApiKeyAuth` (`fetch_credential/2` → `Applications.get_api_key_by_prefix/1`, `credential_assign/2` → `{:application, key}`) and verify plug tests: a valid `saak_` secret assigns `{:application, key}`, while unknown prefixes, disabled keys, wrong secrets, and other `env_prefix` values still return the same indistinguishable 401

## 3. API keys page and navigation

- [x] 3.1 Add `ApiKeysLive` at `/signaling-server-admin/applications/api-keys` plus its `/signaling-server-admin`-prefixed mirror route (required searchable application filter with "name (channel label)" options, prompt-until-picked, `?application_id=` URL param, add modal with read-only application, one-time secret alert, per-field rename/description/enabled controls, truncated descriptions, horizontal table scroll) and verify LiveView tests cover the prompt state, filtering, add/rename/description/toggle flows, one-time secret display, and inline validation errors
- [x] 3.2 Add an "API keys" sub-item under "Applications" in `admin_components.ex` (`admin_sidebar`) and verify the sidebar renders it and navigating lands on the API keys page

## 4. Final verification

- [x] 4.1 Run `dotenv -e .env.test mix precommit` and verify compile (warnings as errors), formatting, and the full test suite pass

## Workflow follow-up

- Archive/sync `add-signaling-server-api-keys-to-signaling-server-admin-portal` before this change, so the `signaling-server-api` capability its delta modifies exists in the main specs.
