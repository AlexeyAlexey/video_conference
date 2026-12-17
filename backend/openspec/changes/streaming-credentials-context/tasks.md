# Tasks

## 1. Move the stream-credential minting modules

- [x] 1.1 Move `lib/video_conference/telephone_switchboard/auth_token.ex` to `lib/video_conference/streaming/auth_token.ex` as `VideoConference.Streaming.AuthToken`; move `test/lib/video_conference/telephone_switchboard/auth_token_test.exs` and `test/support/telephone_switchboard_auth_token_test_helper.ex` alongside it (`Streaming.AuthTokenTestHelper`) and verify `dotenv -e .env.test mix test test/lib/video_conference/streaming/auth_token_test.exs` passes
- [x] 1.2 Move `lib/video_conference/telephone_switchboard/connection_credentials.ex` to `lib/video_conference/streaming/connection_credentials.ex` as `VideoConference.Streaming.ConnectionCredentials`, updating its `AuthToken` alias and all callers (`SharedLinks.ConnectionCredentials`, `PhoneCalls`, the moved test file); verify `dotenv -e .env.test mix test test/lib/video_conference/streaming/connection_credentials_test.exs` passes

## 2. Shared remote pipeline

- [x] 2.1 Create `lib/video_conference/streaming/connection_info.ex` — `Streaming.ConnectionInfo.execute(keys)` wrapping `StreamService.self_credential/0`, `self_signing_parameters/0`, and `RestAPI.connection_info/3` with the existing error mapping (422 → remote detail, else logged `:service_unavailable`); verify with a unit test covering success, remote 422 detail, missing self app, and transport failure

## 3. SharedLink credential extraction

- [x] 3.1 Create `lib/video_conference/streaming/shared_link/connection_credentials.ex` — `execute(link_id:, country_code:, stream_types:, participant_id:)` building `keys`, calling `Streaming.ConnectionInfo`, and reducing entries through `Streaming.ConnectionCredentials.for(connection_type: "conference", ...)`; verify with `streaming/shared_link/connection_credentials_test.exs` covering per-type `switchboard_*_uri`/`cert_hash` output, missing-entry failure, and 422/503 surfaces
- [x] 3.2 Create `lib/video_conference/streaming/shared_link.ex` facade delegating `connection_credentials/1` to `ConnectionCredentials.execute/1`; verify compilation and coverage via the 3.1 test
- [x] 3.3 Slim `TelephoneSwitchboard.SharedLinks.ConnectionCredentials` to orchestration — `one_by`, password gate, `participant_id` minting, `Streaming.SharedLink` + `Signaling.SharedLink` calls, envelope merge — and drop the moved helpers/aliases; verify `dotenv -e .env.test mix test test/lib/video_conference/telephone_switchboard/shared_links test/video_conference_web/controllers/shared_link_public_controller_test.exs` passes unchanged

## 4. PhoneCall credential extraction

- [x] 4.1 Create `lib/video_conference/streaming/phone_call/connection_credentials.ex` — `execute(phone_call_id:, called_at:, country_code:, from_host_id:, from:, to_host_id:, to:, direction:, stream_types:)` mirroring 3.1 with the `phone_call` `for` clause; verify with `streaming/phone_call/connection_credentials_test.exs` covering outcome/income participant selection, key pinning, and error surfaces
- [x] 4.2 Create `lib/video_conference/streaming/phone_call.ex` facade delegating `connection_credentials/1`; verify compilation and coverage via the 4.1 test
- [x] 4.3 In `TelephoneSwitchboard.PhoneCalls.connection_credentials/1`, replace the four stream helpers and `build_credentials` with scalar conversion (`PhoneCall.country/1`, `unix_milli/1`) + one `Streaming.PhoneCall` call, keeping `check_if_not_call_himself` and `fetch_or_create_call`; verify `dotenv -e .env.test mix test test/lib/video_conference/telephone_switchboard/phone_calls_test.exs` passes unchanged

## 5. Integration check

- [x] 5.1 Run `dotenv -e .env.test mix precommit` and fix any warnings or failures; verify no references to `TelephoneSwitchboard.ConnectionCredentials` or `TelephoneSwitchboard.AuthToken` remain (`rg` over `lib/` and `test/`)

## Workflow follow-up

- Archive the change after the project's review requirements are satisfied.
