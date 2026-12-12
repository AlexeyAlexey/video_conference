# Tasks

## 1. Configuration

- [x] 1.1 Add `config :video_conference, :signaling_server, url: ..., private_key: ...` from `SIGNALING_SERVER_URL` / `SIGNALING_SERVER_PRIVATE_KEY` in `config/runtime.exs` top level (all envs); verify `Application.get_env(:video_conference, :signaling_server)` returns both values in `dotenv -e .env iex -S mix`
- [x] 1.2 Add `SIGNALING_SERVER_URL` and `SIGNALING_SERVER_PRIVATE_KEY` to `.env` (dev) and `.env.test` (throwaway private key matching signaling_server's committed `JWT_PUBLIC_KEY`); document both in `.env.example`; verify `dotenv -e .env.test mix test` still boots with the vars present

## 2. Signaling context

- [x] 2.1 Create `VideoConference.Signaling.AuthToken` (Joken RS256 signer from the env PEM with `\n` normalization, `generate_token/1` producing `topic_prefix`/`shared_link_id`/integer `participant_id`/`exp` claims); verify unit tests cover claim contents, future `exp`, and signature verification against the public half
- [x] 2.2 Create `VideoConference.Signaling.SharedLink.ConnectionCredentials` returning `{:ok, %{"signaling_server_opts" => %{"uri" => "<url>/websocket", "topic" => "shared_link_conference:<link_id>", "token" => "<jwt>"}}}` or `{:error, :service_unavailable}` on missing/misconfigured env; verify tests cover the opts shape and both failure cases
- [x] 2.3 Create `VideoConference.Signaling.SharedLink` facade delegating `connection_credentials(link_id:, participant_id:)` to `ConnectionCredentials.execute/1`; verify the delegation compiles and is exercised by the 2.2 tests

## 3. Credential pipeline integration

- [x] 3.1 Call `Signaling.SharedLink.connection_credentials/1` from `TelephoneSwitchboard.SharedLinks.ConnectionCredentials.provide_credentials` after `participant_id` is minted and merge `signaling_server_opts` into the credentials map; verify pipeline tests assert the field, the token's integer `participant_id` equals the issued one, the `uri`/`topic` fields, and `topic_prefix`/`shared_link_id`/`exp` claims
- [x] 3.2 Add `"signaling_server_opts"` to `SharedLinkPublicJSON.conference_credentials`; verify the controller test asserts the response field and its `uri`/`topic`/`token` keys
- [x] 3.3 Verify missing signaling env surfaces as HTTP 503 in the controller test (same surface as missing self credential)

## 4. Verification

- [x] 4.1 Run `dotenv -e .env.test mix precommit` and fix any pending issues
