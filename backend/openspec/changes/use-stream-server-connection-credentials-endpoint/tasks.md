# Tasks

## 1. RestAPI client

- [x] 1.1 Add `connection_credentials/3` to `lib/video_conference/admin_portal/stream_service/rest_api.ex` — `post(host, api_key, "#{@base_path}/connection-credentials", params)` accepting `%{keys: [...], participant_id: ...}`, doc'd like `connection_info/3`; verify with a `RestAPI` test asserting the POST path, `x-api-key` header, JSON body, and the `{:ok, body}` / `{:error, status, body}` / `{:error, exception}` mappings (`dotenv -e .env.test mix test test/lib/video_conference/admin_portal/stream_service/rest_api_test.exs`)

## 2. Test seams

- [x] 2.1 Add `stub_connection_credentials` to `StreamServiceFixtures` (test/support/fixtures/) modeled on `SignalingServicesFixtures.stub_shared_link_credentials`: a `plug:` responding to `POST /stream-server-admin/api/application/connection-credentials` with a configurable credential-entry list and reporting `{:remote_request, %{method, path, headers, body}}` to the test process; verify it compiles and is usable from the rewritten credentials test in 3.2

## 3. Rewrite SharedLink.ConnectionCredentials

- [x] 3.1 Rewrite `lib/video_conference/streaming/shared_link/connection_credentials.ex` — `execute(link_id:, country_code:, stream_types:, participant_id:)` resolves `StreamService.self_credential()`, calls `RestAPI.connection_credentials/3` with `keys` entries `%{key: "conference/<type>/<link_id>", country_code: <cc>, stream_type: <type>}` per stream type plus `participant_id`, adapts each returned entry by its echoed `stream_type` into `switchboard_<type>_uri` (entry `uri` verbatim) and `switchboard_<type>_server_cert_hash` (entry `cert_hash`), and maps errors exactly like `Signaling.SharedLink.ConnectionCredentials` (422 → remote detail; missing/malformed entry, missing self credential, transport or other remote error → logged `:service_unavailable`)
- [x] 3.2 Rewrite `test/lib/video_conference/streaming/shared_link/connection_credentials_test.exs` against the `stub_connection_credentials` seam — cover `switchboard_audio_*`/`switchboard_video_*` output from stubbed `uri`/`cert_hash`, the `conference/<type>/<link_id>` key shape and `participant_id` in the sent body, remote 422 detail pass-through, missing/malformed entry → `:service_unavailable`, and missing self credential → `:service_unavailable`; verify `dotenv -e .env.test mix test test/lib/video_conference/streaming/shared_link/connection_credentials_test.exs` passes

## 4. Call site and dead code

- [x] 4.1 In `lib/video_conference_web/controllers/shared_link_public_controller.ex` change both hardcoded `stream_types:` lists from `["audio", "video", "event"]` to `["audio", "video"]`; verify `SharedLinkPublicJSON` renders `stream_server_event_uri`/`stream_server_event_server_cert_hash` as `null` with no code change
- [x] 4.2 Delete the `connection_type: "conference"` clause and the `stream_type not in @stream_type` fallback clause from `lib/video_conference/streaming/connection_credentials.ex` and their cases in `test/lib/video_conference/streaming/connection_credentials_test.exs`; keep the `phone_call` clause and `switchboard_auth_token/2`; verify `dotenv -e .env.test mix test test/lib/video_conference/streaming/connection_credentials_test.exs` passes

## 5. Verify

- [x] 5.1 Run `dotenv -e .env.test mix precommit` and fix any pending issues (compile warnings, unused deps, formatting, test failures)
