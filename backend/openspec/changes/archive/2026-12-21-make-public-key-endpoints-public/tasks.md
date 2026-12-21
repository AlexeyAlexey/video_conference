# Tasks

## 1. Stream server portal — public endpoint

- [x] 1.1 Create `lib/video_conference_web/stream_server_admin_portal/controllers/public/` siblings: `PublicKeyValidations` (`validate/1`: `id` present and UUID-castable → `:ok`, else `{:error, :bad_request}`), `PublicKeyJSON` (`show/1` → `%{id, key, algorithm}`), `PublicKeyErrorJSON` (`error/1` + `status/1`) — verify `mix compile` succeeds
- [x] 1.2 Create `Public.PublicKeyController` (`show`: `with` pipeline — validations → `SigningKeys.get_enabled_signing_key(params["id"])` → `render(conn, :show, key: key)`; `error/2` through `PublicKeyErrorJSON.status/1`; no `api_credential` access) and delete `controllers/public_key_controller.ex` — verify `mix compile` is clean
- [x] 1.3 In `stream_server_admin_portal/router.ex` add `scope "/api/public", VideoConferenceWeb.StreamServerAdminPortal.Public` with `pipe_through [:api]` and `get "/stream-server/public-key", PublicKeyController, :show`; delete the old route and its now-empty `[:api, ApiKeyAuth]` scope — verify `mix phx.routes | grep public-key` lists `GET /api/public/stream-server/public-key` on the new module
- [x] 1.4 Move the test to `test/video_conference_web/stream_server_admin_portal/controllers/public/public_key_controller_test.exs` (module `Public.PublicKeyControllerTest`, `@path` → `/stream-server-admin/api/public/stream-server/public-key`): drop `put_req_header`/secret helpers and the four auth tests; params now use `id`; happy path sends no header; add a test that a bogus `X-API-Key` still returns 200 — verify `dotenv -e .env.test mix test test/video_conference_web/stream_server_admin_portal/controllers/public/public_key_controller_test.exs` passes
- [x] 1.5 Update `README.md`: the public-key table row's path → `/stream-server-admin/api/public/stream-server/public-key?id=`, param `public_key_id` → `id`, and credential → none/public, and note the exemption in the "JSON API — authenticated by X-API-Key" prose — verify the documented `curl`-able URL matches `mix phx.routes`

## 2. Signaling server portal — public endpoint

- [x] 2.1 Move `public_key_controller.ex`, `public_key_json.ex`, `public_key_validations.ex`, `public_key_error_json.ex` into `controllers/public/` and rename the modules to `SignalingServerAdminPortal.Public.PublicKey*`; drop `signaling_server_credential/1` and the `api_credential` `with` step; update moduledoc/`@doc` (no `ApiKeyAuth`, unauthenticated) — verify `mix compile` is clean
- [x] 2.2 In `signaling_server_admin_portal/router.ex` add `scope "/api/public", VideoConferenceWeb.SignalingServerAdminPortal.Public` with `pipe_through [:api]` and `get "/signaling-server/public-key", PublicKeyController, :show`; delete the old route and its now-empty `[:api, ApiKeyAuth]` scope — verify `mix phx.routes | grep public-key` lists `GET /api/public/signaling-server/public-key` on the new module
- [x] 2.3 Move the test to `test/video_conference_web/signaling_server_admin_portal/controllers/public/public_key_controller_test.exs` (module `Public.PublicKeyControllerTest`, `@path` → `/signaling-server-admin/api/public/signaling-server/public-key`): drop secret helpers and the four auth tests; params now use `id`; happy path sends no header; add a bogus-`X-API-Key` → 200 test — verify `dotenv -e .env.test mix test test/video_conference_web/signaling_server_admin_portal/controllers/public/public_key_controller_test.exs` passes
- [x] 2.4 Update `README.md` signaling section: note the public-key exemption in the "JSON API" prose and add a table row for `GET /signaling-server-admin/api/public/signaling-server/public-key?id=` — verify it matches `mix phx.routes`

## 3. Integration

- [x] 3.1 Run `dotenv -e .env.test mix precommit` — compile, format, unused deps, and full test suite all clean
- [x] 3.2 Smoke-check both endpoints on a running server: `GET /stream-server-admin/api/public/stream-server/public-key?id=<id>` and `GET /signaling-server-admin/api/public/signaling-server/public-key?id=<id>` return 200 with no `X-API-Key` and with a bogus one
