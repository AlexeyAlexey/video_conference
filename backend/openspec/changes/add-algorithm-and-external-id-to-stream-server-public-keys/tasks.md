# Tasks

## 1. Schema and migration

- [x] 1.1 Add a migration in `priv/stream_server_admin_portal_repo/migrations/` adding `algorithm` (`:string`, `null: false`, `default: "RS256"`), `external_id` (`:binary_id`, nullable), `deleted_at` (`:utc_datetime_usec`, nullable), and a unique index on `[:application_id, :external_id]` with `where: "external_id IS NOT NULL AND deleted_at IS NULL"`; verify `dotenv -e .env.test mix ecto.migrate` (portal repo) applies cleanly
- [x] 1.2 Update `StreamServerPublicKey`: add `algorithm`, `external_id`, `deleted_at` fields and `supported_algorithms/0` with the same `@algorithms` set as `StreamServiceSigningKey`; cast `algorithm` + `external_id` in `changeset/2` with `validate_inclusion` and `unique_constraint(:external_id, name: <index>)`; verify `mix compile` succeeds
- [x] 1.3 Add `delete_changeset/2` (sets `deleted_at`, keeps `optimistic_lock`) and delete `application_changeset/2`; verify no compile warnings
- [x] 1.4 Cover the changeset in `applications_test.exs` (or a schema test): algorithm defaults to `RS256`, unsupported algorithm errors, `(application_id, external_id)` unique-violation produces a changeset error; verify `dotenv -e .env.test mix test` passes for those cases

## 2. Context and events

- [x] 2.1 Extend `StreamServerPublicKeyWasAdded` with `algorithm` and `external_id` fields and delete `stream_server_public_key_was_moved.ex`; verify `mix compile` succeeds
- [x] 2.2 Make `create_stream_server_public_key/1` idempotent: when `external_id` is present, return the live key matching `(application_id, external_id)` without inserting or appending an event; on a `unique_constraint` violation re-fetch and return the existing key; verify new context tests pass
- [x] 2.3 Change `remove_stream_server_public_key/1` from `Multi.delete` to `Multi.update` with `delete_changeset` (still appends `StreamServerPublicKeyWasRemoved`, now carrying the incremented `lock_version`); verify the removal test shows `deleted_at` set and the event's `lock_version` incremented
- [x] 2.4 Exclude soft-deleted keys in `list_stream_server_public_keys/1`, `get_stream_server_public_key!/1`, and `get_enabled_stream_server_public_key/2`; verify tests show removed keys hidden from all three
- [x] 2.5 Delete `move_stream_server_public_key_to_application/2`; verify `mix compile` and the applications context tests pass after removing move coverage

## 3. LiveView

- [x] 3.1 Remove the "Change app" menu item, `:change_app` modal, `change_app_picked` handler, and related form assigns from `StreamServerPublicKeysLive`; verify the row actions menu offers only "Remove" and `mix compile` succeeds
- [x] 3.2 Add an algorithm `DropdownComponent` to the add modal (`RS256` preselected, `on_change` → `{:algorithm_picked, alg}` round-trip, cloned from `StreamServiceSigningKeysLive`) and an `algorithm` column to the keys table; verify a LiveView test creates a key with a chosen algorithm
- [x] 3.3 Update the LiveView test file: drop change-app tests, add algorithm-dropdown and removal-disappears coverage; verify `dotenv -e .env.test mix test` passes

## 4. Public key API

- [x] 4.1 Add `algorithm` to the `PublicKeyController.show` JSON response; verify the controller test asserts the key's algorithm in the 200 body
- [x] 4.2 Verify a removed (soft-deleted) key still 404s through the endpoint via `get_enabled_stream_server_public_key/2`; verify the controller test covers it

## 5. Final check

- [x] 5.1 Run `dotenv -e .env.test mix precommit` and fix any pending issues
