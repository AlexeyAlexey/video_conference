# Tasks

## 1. Migration

- [x] 1.1 Add a migration that drops `stream_service_apps_name_index` and `stream_service_apps_one_self_index`, removes the `deleted_at` column from `stream_service_apps`, then recreates the indexes — `name` as a plain unique index and `self` as a partial unique index `WHERE self` (SQLite cannot drop a column referenced by an index); verify `dotenv -e .env.test mix ecto.migrate` succeeds and duplicate `name`/second `self` rows are still rejected

## 2. Schema and context

- [x] 2.1 Remove `field :deleted_at` from `StreamServiceApp`, drop the `is_nil(a.deleted_at)` predicates in `unique_name`/`unique_self` (name uniqueness now covers every row), and update the moduledoc; verify duplicate-name and second-`self` changeset tests still pass
- [x] 2.2 In `StreamService`, drop `is_nil(a.deleted_at)` from `get_app!/1` and `list_apps/1`, remove the now-unused `not_deleted/1` helper, and update the moduledoc/docs; verify `get_app!` returns a disabled app and `list_apps` includes disabled apps in tests
- [x] 2.3 Gate credential resolution on `enabled`: `enabled_api_key_secret` (app join) gets `a.enabled == true`, the `self_app` variant gets `a.enabled == true`, and `has_enabled_api_key?/1` joins the app and requires `a.enabled == true`; verify context tests cover `{:error, :no_self_app}` for a disabled self app and `{:error, :no_enabled_api_key}` for a disabled app with an enabled key

## 3. Fixtures and tests

- [x] 3.1 Remove `StreamServiceFixtures.soft_delete_app/1` and rewrite its call sites to use `StreamService.disable_app/1` or delete the obsolete cases (`get_app!` on a deleted app, deleted-name reuse, soft-deleted self app) per design.md; verify `stream_service_test.exs` passes
- [x] 3.2 Update the three admin-portal LiveView tests (`stream_service_apps_live_test`, `stream_service_api_keys_live_test`, `stream_service_signing_keys_live_test`): soft-deleted-app setups become disabled apps, and the signing-keys page test asserts the "No enabled API key" publish hint for a disabled app; verify all three files pass

## 4. Verification

- [x] 4.1 Run `dotenv -e .env.test mix precommit` and fix any pending issues
