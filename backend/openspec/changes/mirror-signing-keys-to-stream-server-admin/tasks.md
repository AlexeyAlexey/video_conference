# Tasks

## 1. Domain layer

- [x] 1.1 Add a `create_signing_keys` migration in `priv/stream_server_admin_portal_repo/migrations` mirroring `priv/signaling_server_admin_portal_repo/migrations/20261214140000_create_signing_keys.exs`; verify `dotenv -e .env mix ecto.migrate` (or the portal repo migration task) creates `signing_keys` in the stream server admin database
- [x] 1.2 Create `lib/video_conference/stream_server_admin_portal/key_encryption.ex` mirroring `SignalingServerAdminPortal.KeyEncryption` but reading `Application.get_env(:video_conference, :stream_server_keys)` (already wired to `SECRET_KEY_TO_ENCRYPT_PRIVATE_KEY` in `config/runtime.exs` and `config/test.exs`); verify `test/lib/video_conference/stream_server_admin_portal/key_encryption_test.exs` (mirrored from the signaling test) passes with `dotenv -e .env.test mix test`
- [x] 1.3 Create `lib/video_conference/stream_server_admin_portal/signing_keys/signing_key.ex` mirroring `SignalingServerAdminPortal.SigningKeys.SigningKey` — same fields, algorithm map, changesets, and pasted-pair validation — and `lib/video_conference/stream_server_admin_portal/signing_keys.ex` mirroring the context including `first_enabled_signing_key/0`, `decrypt_signing_key/1`, and `generate_key_pair/1`; verify `test/lib/video_conference/stream_server_admin_portal/signing_keys_test.exs` and `signing_keys/signing_key_test.exs` (mirrored) pass

## 2. Web layer

- [x] 2.1 Create `lib/video_conference_web/stream_server_admin_portal/live/signing_keys_live.ex` mirroring `SignalingServerAdminPortal.SigningKeysLive`; verify the mirrored `test/video_conference_web/stream_server_admin_portal/live/signing_keys_live_test.exs` passes
- [x] 2.2 Add `live "/signing-keys", SigningKeysLive, :index` and the `/stream-server-admin/signing-keys` mirror route to `lib/video_conference_web/stream_server_admin_portal/router.ex`; verify the LiveView test covers both the page mount and unauthenticated redirect
- [x] 2.3 Add the "Signing keys" sidebar link (`sidebar-signing-keys-link`) to `lib/video_conference_web/stream_server_admin_portal/admin_components.ex` between the "Stream servers" and "Applications" groups; verify a test or manual check shows the link on an authenticated portal page and navigates to `/stream-server-admin/signing-keys`

## 3. Final checks

- [x] 3.1 Run `dotenv -e .env.test mix precommit` and fix all failures
- [x] 3.2 Run `openspec validate mirror-signing-keys-to-stream-server-admin` and fix all issues
