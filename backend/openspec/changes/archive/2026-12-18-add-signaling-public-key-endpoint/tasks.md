# Tasks

## 1. Context lookup

- [x] 1.1 Add `get_enabled_signing_key/1` to `VideoConference.SignalingServerAdminPortal.SigningKeys` (port from `StreamServerAdminPortal.SigningKeys`: enabled + non-deleted by id, `{:error, :not_found}` otherwise); add a `describe` block in `signing_keys_test.exs` covering found/missing/disabled/deleted and verify with `dotenv -e .env.test mix test test/lib/video_conference/signaling_server_admin_portal/signing_keys_test.exs`

## 2. Endpoint

- [x] 2.1 Create `PublicKeyValidations` (`validate/1`: `public_key_id` present and UUID-castable, else `{:error, :bad_request}`), `PublicKeyJSON` (`show/1` → `%{public_key_id, key, algorithm}`), and `PublicKeyErrorJSON` (`error/1` + `status/1` mapping) under `lib/video_conference_web/signaling_server_admin_portal/controllers/` — verify `mix compile` succeeds
- [x] 2.2 Create `PublicKeyController.show/2` — `with` pipeline: `{:signaling_server, key}` credential match (`{:application, _}` → `:unauthorized`), validations, `SigningKeys.get_enabled_signing_key/1`, `render(conn, :show, ...)`; errors via `error/2` through `PublicKeyErrorJSON.status/1` — verify `mix compile` succeeds
- [x] 2.3 Add `scope "/", VideoConferenceWeb.SignalingServerAdminPortal` block piped through `[:api, ApiKeyAuth]` with `get "/api/signaling-server/public-key", PublicKeyController, :show` in the signaling portal router — verify `mix phx.routes | grep public-key` lists it

## 3. Controller test

- [x] 3.1 Create `test/video_conference_web/signaling_server_admin_portal/controllers/public_key_controller_test.exs` mirroring the stream-side test: happy path returns `{public_key_id, key, algorithm}`; missing header/wrong secret/disabled `sigak_` credential → 401; valid `saak_` credential → 401; malformed or missing `public_key_id` → 400; unknown/disabled/deleted key → 404 — verify with `dotenv -e .env.test mix test test/video_conference_web/signaling_server_admin_portal/controllers/public_key_controller_test.exs`

## 4. Verification

- [x] 4.1 Run `dotenv -e .env.test mix precommit` and fix any issues
