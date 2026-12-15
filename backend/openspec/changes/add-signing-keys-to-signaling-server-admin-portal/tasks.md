# Tasks

## 1. Encryption and data layer

- [x] 1.1 Add `VideoConference.SignalingServerAdminPortal.KeyEncryption` (`lib/video_conference/signaling_server_admin_portal/key_encryption.ex`) mirroring `AdminPortal.StreamService.KeyEncryption` but reading `Application.get_env(:video_conference, :signaling_server_keys)[:encryption_secret]`; add the `config :video_conference, :signaling_server_keys, encryption_secret:` slot to `config/runtime.exs` (fed by `SECRET_KEY_TO_ENCRYPT_PRIVATE_KEY`) and `config/test.exs` (env var with test fallback); verify encrypt/decrypt round-trips in a unit test
- [x] 1.2 Create a migration in `priv/signaling_server_admin_portal_repo/migrations` adding `signing_keys` (binary_id PK, `name` NOT NULL, `algorithm` NOT NULL default `"RS256"`, `public_key` text NOT NULL, `private_key` text nullable, `enabled` NOT NULL default true, `lock_version` NOT NULL default 1, `deleted_at` utc_datetime_usec, timestamps); verify `dotenv -e .env mix ecto.migrate` migrates the portal repo cleanly
- [x] 1.3 Add `SigningKeys.SigningKey` schema (`lib/video_conference/signaling_server_admin_portal/signing_keys/signing_key.ex`, table `signing_keys`) with `changeset/2` (encrypts `private_key` before insert via `KeyEncryption`, validates algorithm inclusion, validates the pasted pair — private key parses, its key type fits the selected algorithm, and its derived public half equals `public_key`), plus `name_changeset/2`, `enabled_changeset/2`, `delete_changeset/2` (sets `deleted_at` and nulls `private_key`), each applying `optimistic_lock(:lock_version)`, and `supported_algorithms/0` + `jose_key_params/1` mirroring the stream schema; verify schema tests cover required fields, algorithm validation, each paste-validation failure, ciphertext-only `private_key` persistence, and soft-delete wiping

## 2. Context API

- [x] 2.1 Add `VideoConference.SignalingServerAdminPortal.SigningKeys` (`lib/video_conference/signaling_server_admin_portal/signing_keys.ex`) with `list_signing_keys/0` (non-deleted, ordered by name), `get_signing_key!/1` (non-deleted or raise), `create_signing_key/1`, `generate_key_pair/1` (JOSE), `generate_signing_key/1` returning `{:ok, key, public_pem}`, `rename_signing_key/2`, `enable_/disable_signing_key/1`, `delete_signing_key/1`, and `change_signing_key/2`, all updates passing `stale_error_field: :lock_version` and emitting no events; verify context tests cover listing/ordering, paste and generate paths (private key never persisted in plaintext), per-field updates bumping `lock_version`, stale-write failure, and soft-delete hiding

## 3. Portal page

- [x] 3.1 Add routes `live "/signing-keys", SigningKeysLive, :index` and the `/signaling-server-admin`-prefixed mirror route in the portal router's authenticated `live_session`; verify a LiveView test mounts the page at the public path without the unauthorized-mount reload loop
- [x] 3.2 Add a top-level "Signing keys" item between "Signaling servers" and "Applications" in the signaling portal `admin_components.ex` sidebar; verify a LiveView test sees the sidebar link navigating to the new page
- [x] 3.3 Build `SigningKeysLive` index mirroring `StreamServiceSigningKeysLive` minus the app filter, publish action, and key-id edit: add modal with paste/generate segmented mode (generate hides both PEM fields), `DropdownComponent` algorithm picker via `algorithm_picked` handle_info, `phx-change` validation running the full pair checks, and save wiring `create_`/`generate_signing_key`; verify LiveView tests cover both add modes, each paste-validation error surfacing in the form, and the plaintext private key never being re-rendered
- [x] 3.4 Build the table and row actions: name + rename pencil, key id showing the record `id`, algorithm, masked public key opening a reveal modal (auto-opened after generate with the fresh public PEM and a copy affordance), enabled checkbox toggling via enable/disable, and a row-actions popover with Remove opening a confirm modal; verify LiveView tests cover rename, reveal, the toggle, removal disappearing from the list, and the stale-`lock_version` error path

## 4. Test support and verification

- [x] 4.1 Extend `test/support/fixtures/signaling_server_admin_portal_fixtures.exs` with a `signing_key_fixture` (and a generated-pair helper for paste tests); verify it is used by the context and LiveView tests above
- [x] 4.2 Run `dotenv -e .env.test mix precommit` and verify compile, format, and the full test suite pass with no warnings
