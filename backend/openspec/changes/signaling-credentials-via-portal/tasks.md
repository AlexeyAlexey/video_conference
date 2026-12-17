# Tasks

## 1. Signaling service REST client and test seam

- [x] 1.1 Create `lib/video_conference/admin_portal/signaling_services/rest_api.ex` as `VideoConference.AdminPortal.SignalingServices.RestAPI` — clone of `StreamService.RestAPI` with `@base_path "/signaling-server-admin/api/application"`, a `shared_link_connection_credentials(host, api_key, params)` POST sending `country_code`, `shared_link_id`, `participant_id` as JSON with the `saak_` secret in `X-API-Key`, and the `:signaling_service_rest_api` env merge for test stubs; verify it compiles
- [x] 1.2 Extend `test/support/fixtures/signaling_services_fixtures.ex` with `self_app_fixture` (enabled `shared_link_conference` app + enabled `saak_` key + `self`), `stub_remote(plug)`, and `stub_shared_link_credentials(responder)` reporting `{:remote_request, detail}` — modeled on `StreamServiceFixtures`; verify the fixture module compiles
- [x] 1.3 Add `test/lib/video_conference/admin_portal/signaling_services/rest_api_test.exs` covering 2xx → `{:ok, body}`, non-2xx → `{:error, status, body}`, transport error → `{:error, exception}`, and the `X-API-Key` header; verify `dotenv -e .env.test mix test test/lib/video_conference/admin_portal/signaling_services/` passes

## 2. Rewrite signaling shared-link credentials around the remote call

- [x] 2.1 Rewrite `lib/video_conference/signaling/shared_link/connection_credentials.ex` to resolve `SignalingServices.self_credential("shared_link_conference")`, call the new `RestAPI.shared_link_connection_credentials/3`, and adapt `%{uri, topic, token}` into the `signaling_server_opts` envelope — 422 → error detail string, self-credential/transport/malformed-response failures → `:service_unavailable` with a log
- [x] 2.2 Update `lib/video_conference/signaling/shared_link.ex` so `connection_credentials/1` requires `country_code:` and forwards it; update `lib/video_conference/telephone_switchboard/shared_links/connection_credentials.ex` to pass `country_code: link_country(shared_link)`; verify the app compiles
- [x] 2.3 Rewrite `test/lib/video_conference/signaling/shared_link/connection_credentials_test.exs` around `self_app_fixture` + `stub_shared_link_credentials`: happy path asserts the request path, `x-api-key`, and body (`country_code`, `shared_link_id`, `participant_id`) and the `signaling_server_opts` shape; add cases for 422 detail pass-through, missing self app, missing enabled key, and remote failure; verify the file passes

## 3. Update callers' tests and remove dead code

- [x] 3.1 Update `test/lib/video_conference/telephone_switchboard/shared_links/connection_credentials_test.exs` and `test/video_conference_web/controllers/shared_link_public_controller_test.exs`: replace `Signaling.AuthTokenTestHelper.stub_signaling_config`/`verify_token` usage with the signaling self-app fixture and remote stub (asserting `country_code` matches the link's country, `"any"` when unset); verify both files pass
- [x] 3.2 Delete `lib/video_conference/signaling/auth_token.ex`, `test/lib/video_conference/signaling/auth_token_test.exs`, and `test/support/signaling_auth_token_test_helper.ex`; remove the `config :video_conference, :signaling_server` block from `config/runtime.exs` and `SIGNALING_SERVER_URL`/`SIGNALING_SERVER_PRIVATE_KEY` from `.env` and `.env.test`; verify `grep -rn "SIGNALING_SERVER_URL\|SIGNALING_SERVER_PRIVATE_KEY\|signaling_server," config lib test` returns nothing outside `signaling_server_admin_portal`/`signaling_server_keys`

## 4. Final verification

- [x] 4.1 Run `dotenv -e .env.test mix precommit` and fix any failures — compile (warnings as errors), format, full test suite green
