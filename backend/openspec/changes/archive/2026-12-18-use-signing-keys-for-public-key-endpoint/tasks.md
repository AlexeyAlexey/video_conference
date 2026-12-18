# Tasks

## 1. Signing-keys lookup

- [x] 1.1 Add `SigningKeys.get_enabled_signing_key/1` — non-raising, returns `{:ok, %SigningKey{}}` for an enabled, non-deleted key by id and `{:error, :not_found}` for missing, disabled, or soft-deleted keys (see design.md). Cover it in `test/lib/video_conference/stream_server_admin_portal/signing_keys_test.exs` for all four cases and verify with `dotenv -e .env.test mix test test/lib/video_conference/stream_server_admin_portal/signing_keys_test.exs`

## 2. Endpoint rework

- [x] 2.1 Rewrite `PublicKeyController.show/2` per design.md: keep the `ssak_`-only credential check and `with` + error-atom structure; validate only `public_key_id` via `Ecto.UUID.cast` (400 on missing/malformed); fetch via `SigningKeys.get_enabled_signing_key/1`; respond `%{public_key_id, key, algorithm}` (drop `application_id`); delete the `application_id` param, `ensure_application`, `authorize`, and `fetch_key(application_id, _)` steps. Verify `mix compile --warnings-as-errors` is clean
- [x] 2.2 Rewrite `test/video_conference_web/stream_server_admin_portal/controllers/public_key_controller_test.exs` for the new matrix using `signing_key_fixture`/`stream_server_api_key_with_secret_fixture`: 200 with `public_key_id`/`key`/`algorithm` and no `application_id`; 400 missing/malformed `public_key_id`; 401 no header, wrong secret, disabled `ssak_` credential, valid `aak_` credential; 404 unknown, disabled (`SigningKeys.disable_signing_key/1`), and soft-deleted (`SigningKeys.delete_signing_key/1`) keys; stale `application_id` param still succeeds. Verify with `dotenv -e .env.test mix test test/video_conference_web/stream_server_admin_portal/controllers/public_key_controller_test.exs`

## 3. Documentation

- [x] 3.1 Update the `GET /stream-server-admin/api/stream-server/public-key` row in the README route table (line ~111): params become `?public_key_id=` only and the purpose describes fetching a signing key's public material — no application assignment required

## 4. Verification

- [x] 4.1 Run `dotenv -e .env.test mix precommit` and confirm compile, format, and the full test suite pass
