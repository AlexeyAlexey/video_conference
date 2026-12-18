# Tasks

## 1. Rework Streaming.PhoneCall to delegate to the remote endpoint

- [x] 1.1 Rewrite `Streaming.PhoneCall.ConnectionCredentials.execute/1` to accept `(phone_call_id:, country_code:, participant_id:, stream_types:)`: build one `%{key: "phone_call/<type>/<phone_call_id>", country_code: <input>, stream_type: <type>}` entry per stream type, resolve the self app credential, call `AdminPortal.StreamService.RestAPI.connection_credentials/3` with `%{keys: keys, participant_id: participant_id}`, and adapt each returned entry into `switchboard_<type>_uri` / `switchboard_<type>_server_cert_hash` — mirroring `Streaming.SharedLink.ConnectionCredentials` (422 → remote detail string; missing/malformed entry, missing self credential, transport or other remote failure → `{:error, :service_unavailable}`). Verify: `mix compile` succeeds.
- [x] 1.2 Update the `Streaming.PhoneCall.connection_credentials/1` facade to the new signature (`phone_call_id`, `country_code`, `participant_id`, `stream_types`) and delegate. Verify: `mix compile` succeeds.
- [x] 1.3 Rewrite `test/lib/video_conference/streaming/phone_call/connection_credentials_test.exs` around `stub_connection_credentials/1`: assert the request carries `participant_id` and one keys entry per stream type with `key` `"phone_call/<type>/<id>"` and the passed `country_code`; assert `switchboard_*` fields map from entry `uri`/`cert_hash`; assert 422 surfaces the remote detail; assert missing self credential, missing/malformed entry, and transport/other remote failures return `{:error, :service_unavailable}`. Verify: `dotenv -e .env.test mix test test/lib/video_conference/streaming/phone_call/connection_credentials_test.exs` passes.

## 2. Update the PhoneCalls call site

- [x] 2.1 In `TelephoneSwitchboard.PhoneCalls.connection_credentials/1` (public signature unchanged), derive `participant_id` as the requesting party's phone — `from` for `outcome`, `to` for `income` — and call `Streaming.PhoneCall.connection_credentials(phone_call_id: phone_call.id, country_code: "any", participant_id: participant_id, stream_types: stream_types)`; remove the now-unused `unix_milli/1` helper and any other dead derivations. Verify: `mix compile` succeeds.
- [x] 2.2 Update `test/lib/video_conference/telephone_switchboard/phone_calls_test.exs` to stub `stub_connection_credentials/1`: assert outcome issues `participant_id` = caller and income issues `participant_id` = callee, both with keys `"phone_call/<type>/<call_id>"` and `country_code` `"any"`; keep coverage for call creation, pending-call lookup, `call_not_found`, and self-call rejection. Verify: `dotenv -e .env.test mix test test/lib/video_conference/telephone_switchboard/phone_calls_test.exs` passes.
- [x] 2.3 Update `test/video_conference_web/channels/phone_channel_test.exs` to stub `stub_connection_credentials/1` and keep the `call`/`income_call` reply assertions. Verify: `dotenv -e .env.test mix test test/video_conference_web/channels/phone_channel_test.exs` passes.

## 3. Remove the local signing stack

- [x] 3.1 Delete `lib/video_conference/streaming/connection_info.ex`, `lib/video_conference/streaming/connection_credentials.ex`, `lib/video_conference/streaming/auth_token.ex`, their tests (`test/lib/video_conference/streaming/connection_info_test.exs`, `test/lib/video_conference/streaming/connection_credentials_test.exs`), and `test/support/streaming_auth_token_test_helper.ex` if no test still uses it; also remove `stub_connection_info/1` from `test/support/fixtures/stream_service_fixtures.ex` if unreferenced. Verify: `rg "Streaming\.(ConnectionInfo|ConnectionCredentials|AuthToken)|AuthTokenTestHelper|stub_connection_info" lib test` returns no matches and `mix compile` succeeds.

## 4. Full verification

- [x] 4.1 Run `dotenv -e .env.test mix test` and confirm the whole suite passes.
- [x] 4.2 Run `dotenv -e .env.test mix precommit` and confirm it finishes clean.
