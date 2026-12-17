# Tasks

## 1. Schema and migration

- [x] 1.1 Create migration `create_signaling_service_app_api_keys`: `id` `:binary_id` autogen PK, `signaling_service_app_id` `:string` `references(:signaling_service_apps, type: :string)` `null: false`, `name` `null: false`, `api_key` `:text`, `enabled` `default: true null: false`, `lock_version` `default: 1 null: false`, `deleted_at` `:utc_datetime_usec`, timestamps; index on `signaling_service_app_id`; partial unique index `one_enabled` on `signaling_service_app_id` `WHERE enabled AND deleted_at IS NULL`. Verify `dotenv -e .env.test mix ecto.migrate` succeeds.
- [x] 1.2 Create `AdminPortal.SignalingServices.KeyEncryption` (copy of `StreamService.KeyEncryption` reading `:signaling_server_keys[:encryption_secret]`). Verify `KeyEncryption.encrypt/1 |> KeyEncryption.decrypt/1` round-trips in `iex` or a unit test.
- [x] 1.3 Create `SignalingServiceAppApiKey` schema with `belongs_to :signaling_service_app, SignalingServiceApp, type: :string`; `changeset` (encrypts `api_key` on cast, `enabled_uniqueness` mapping `signaling_service_app_api_keys_signaling_service_app_id_index` to the `enabled` error, `assoc_constraint`), `enabled_changeset`, `name_changeset`, `delete_changeset`. Add `has_many :api_keys` to `SignalingServiceApp`. Verify `mix compile` clean.

## 2. Context functions

- [x] 2.1 Add to `SignalingServices`: `list_api_keys/1` (non-deleted, by name), `get_api_key!/1` (non-deleted), `create_api_key/1`, `rename_api_key/2`, `enable_api_key/1`, `disable_api_key/1`, `change_api_key/2`, `delete_api_key/1` (soft, wipes `api_key`), `decrypt_api_key/1`. Cover each with `signaling_services_test.exs` tests incl. fixtures (`signaling_services_fixtures.ex`).
- [x] 2.2 Add credential resolution: `has_enabled_api_key?(app_id)` and `self_credential(channel_name)` returning `{:ok, host, secret}` / `{:error, :no_self_app}` / `{:error, :no_enabled_api_key}` (disabled self app → `:no_self_app`; disabled key → `:no_enabled_api_key`). Tests cover resolve, no-self-app, self-without-key, disabled-self, disabled-key cases.

## 3. LiveView, route, sidebar

- [x] 3.1 Create `SignalingServices.ApiKeysLive` at `live/signaling_services/api_keys_live.ex` mirroring `StreamServiceApiKeysLive`: `?app_id=` filter via `DropdownComponent`, prompt when no app, keys table (name + rename, masked secret first-12-chars, enabled checkbox, remove), add modal (`saak_…` placeholder, enabled default true, never renders ciphertext back), rename modal, delete modal. Verify via `signaling_services_api_keys_live_test.exs`.
- [x] 3.2 Add routes `live "/signaling-service/apps/api-keys", SignalingServices.ApiKeysLive, :index` and mirror `live "/admin/signaling-service/apps/api-keys", ...` in the `:admin` live_session. Verify page mounts over the public `/admin/...` URL (no unauthorized/reload loop).
- [x] 3.3 Add "API Keys" sub-item under "Signaling Service" in `admin_components.ex` sidebar (`id="sidebar-signaling-service-api-keys-link"`). Verify sidebar link navigates to the page.

## 4. Verification

- [x] 4.1 Run `dotenv -e .env.test mix precommit`; fix any warnings-as-errors, unused deps, formatting, or test failures.
