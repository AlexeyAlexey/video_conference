# Tasks

## 1. Data layer

- [x] 1.1 Create a migration in `priv/signaling_server_admin_portal_repo/migrations` adding `signaling_server_api_keys` (binary_id PK, `signaling_server_id` FK `on_delete: :delete_all` NOT NULL, `name` NOT NULL, `prefix` NOT NULL, `hashed_api_key` NOT NULL, `description`, `enabled` default true NOT NULL, `lock_version` default 1, timestamps) with unique indexes on `prefix` and `(signaling_server_id, hashed_api_key)`; verify `dotenv -e .env mix ecto.migrate` migrates the portal repo cleanly
- [x] 1.2 Add `SignalingServers.ApiKey` schema (`lib/video_conference/signaling_server_admin_portal/signaling_servers/api_key.ex`, table `signaling_server_api_keys`) with `changeset/2` for create and `name_changeset/2`, `description_changeset/2`, `enabled_changeset/2` each applying `optimistic_lock(:lock_version)`; no uniqueness validation on name; virtual `plaintext_key` (redacted); verify schema tests cover required fields, non-unique names, and the hashed-secret unique constraint

## 2. Shared secret module and context API

- [x] 2.1 Add `VideoConference.SignalingServerAdminPortal.ApiKeySecret` (`lib/video_conference/signaling_server_admin_portal/api_key_secret.ex`) with `generate/2`, `prefix/2`, `hash/1` (`Bcrypt.hash_pwd_salt`), and `verify/2` (`Bcrypt.verify_pass`), mirroring the stream portal's module; verify a unit test covers the `sigak_<uuid>_<random>` secret structure
- [x] 2.2 Extend `SignalingServers` with `list_signaling_server_api_keys/1`, `get_signaling_server_api_key!/1`, `get_signaling_server_api_key_by_prefix/1`, `create_signaling_server_api_key/1` (generates a `"sigak"` secret, returns `plaintext_key` once, persists only the hash and the `sigak_<uuid>` prefix), `rename_signaling_server_api_key/2`, `edit_signaling_server_api_key_description/2`, `enable_/disable_signaling_server_api_key/1`, and `change_signaling_server_api_key/2`, all updates passing `stale_error_field: :lock_version` and emitting no events; verify context tests cover one-time plaintext, hashed-only persistence, prefix lookup (hit and miss), per-field updates bumping `lock_version`, and stale-write failure

## 3. API key authentication

- [x] 3.1 Add the `:api` pipeline (`accepts: ["json"]`) to the signaling portal router without any `pipe_through [:api, ApiKeyAuth]` scope — no endpoints are routed yet
- [x] 3.2 Add `VideoConferenceWeb.SignalingServerAdminPortal.ApiKeyAuth` mirroring the stream plug: read `x-api-key`, parse `env_prefix_prefix_id_random`, dispatch `"sigak"` to `get_signaling_server_api_key_by_prefix/1`, `Bcrypt.no_user_verify()` on prefix miss, require `enabled`, bcrypt-verify, assign `{:signaling_server, key}` as `:api_credential`, halt every failure with the same 401 `{"errors": {"detail": "Unauthorized"}}`; verify plug-level tests cover the happy path, missing/malformed header, unknown prefix, unknown env_prefix, disabled key, and wrong secret

## 4. Portal page

- [x] 4.1 Add routes `live "/signaling-servers/api-keys", SignalingServerApiKeysLive, :index` and the `/signaling-server-admin`-prefixed mirror route in the portal router; verify a LiveView test mounts the page at the public path without the unauthorized-mount reload loop
- [x] 4.2 Add an "API keys" sub-item under "Signaling servers" in the signaling portal `admin_components.ex` sidebar; verify a LiveView test sees the sidebar link navigating to the new page
- [x] 4.3 Build `SignalingServerApiKeysLive` index mirroring `StreamServerApiKeysLive`: searchable `DropdownComponent` filter with `"name (host)"` options and no "all" option, `push_patch` to `?signaling_server_id=`, select-a-server prompt with no table and no add action when unpicked; verify LiveView tests cover the prompt state, filtering, search narrowing, and the URL param
- [x] 4.4 Add the event-driven add modal with read-only "name (host)" server display and name/description/enabled fields, `signaling_server_id` injected from the filter on save, and the one-time secret banner with copy + dismiss; verify tests cover creation for the filtered server, inline validation errors, and the secret being shown exactly once
- [x] 4.5 Wire per-field row editing — rename modal, description modal, enabled checkbox toggling via enable/disable — plus the API KEY column showing `prefix` with a copy button; verify LiveView tests cover each per-field edit, the toggle, and the stale-`lock_version` error path

## 5. Test support and verification

- [x] 5.1 Extend `test/support/fixtures/signaling_server_admin_portal_fixtures.exs` with a `signaling_server_api_key_with_secret_fixture` returning `{key, plaintext_secret}`; verify it is used by the plug and context tests above
- [x] 5.2 Run `dotenv -e .env.test mix precommit` and verify compile, format, and the full test suite pass with no warnings
