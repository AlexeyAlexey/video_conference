# Tasks

## 1. Schema and migration

- [x] 1.1 Create the `stream_service_signing_keys` migration (binary_id
  PK, `name`, `key_id`, `algorithm` default `"RS256"`, `public_key`,
  `private_key`, `enabled` default true, required
  `stream_service_app_id` FK, `lock_version`, `deleted_at`, timestamps,
  index on `stream_service_app_id`) and verify `mix ecto.migrate`
  succeeds on dev and test DBs
- [x] 1.2 Add `StreamServiceSigningKey` schema with per-field changesets
  (`changeset`, `name_changeset`, `key_id_changeset`,
  `enabled_changeset`, `delete_changeset`) mirroring
  `StreamServiceAppApiKey`; `private_key` `redact: true` and encrypted
  via `KeyEncryption` on insert; `algorithm` inclusion-validated
  against the supported set; blank `key_id` forces `enabled` false on
  insert and on `key_id_changeset`, while `enabled_changeset` rejects
  enabling without a `key_id`; verify schema tests cover required
  fields, immutability of `public_key`/`private_key`/`algorithm`/
  `stream_service_app_id`, the key_id-gates-enabled rule, and
  ciphertext-on-insert
- [x] 1.3 Add the generation helper (JOSE key pair → PEM export for each
  supported algorithm tuple in design.md) and verify a round-trip test
  passes for every offered algorithm

## 2. Context functions

- [x] 2.1 Add `StreamService` functions: `list_signing_keys/1` (app
  id), `get_signing_key!/1`, `create_signing_key/1` (paste path),
  `generate_signing_key/1` (returns the record plus the one-time public
  PEM), `rename_signing_key/2`, `edit_signing_key_id/2`,
  `set_signing_key_enabled/2` or enable/disable pair,
  `delete_signing_key/1`, and `change_signing_key/2`; verify context
  tests cover listing scoped to the app, enabling failing without
  `key_id`, stale `lock_version` failure, and delete wiping
  `private_key`
- [x] 2.2 Extend `delete_app/1`'s `Ecto.Multi` to soft-delete the app's
  signing keys and null `private_key` in the same transaction; verify
  the cascade test passes alongside the existing API-key cascade

## 3. LiveView, routes, sidebar

- [x] 3.1 Create `StreamServiceSigningKeysLive` at
  `/admin/stream-service/apps/signing-keys` mirroring
  `StreamServiceApiKeysLive`: required `DropdownComponent` app filter
  (`?app_id=` URL param), no-selection prompt, per-field controls
  (rename, `key_id`, enabled checkbox, delete confirm), masked public
  key cell with click-to-reveal modal, add modal supporting paste and
  generate with algorithm select and one-time public PEM display;
  verify LiveView tests cover the filter gating, each per-field edit,
  reveal, generate flow, and that no private key is ever rendered
- [x] 3.2 Add the real route and the `/admin`-prefixed mirror route in
  `AdminPortal.Router` plus the "Signing Keys" sidebar link under
  Stream Service in `admin_components.ex`; verify the page mounts via
  `live` navigation and the sidebar link reaches it

## 4. Integration

- [x] 4.1 Run `dotenv -e .env.test mix precommit` and fix any
  compile warnings, formatting, or test failures

## Workflow follow-up

- Archive the change after the project's review requirements are satisfied.
