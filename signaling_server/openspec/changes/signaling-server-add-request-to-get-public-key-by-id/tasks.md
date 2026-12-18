# Tasks

## 1. Portal client and key cache

- [x] 1.1 Add `SignalingServer.SignalingAdminAPI` — `fetch_public_key/1` issues `GET {base}/signaling-server-admin/api/signaling-server/public-key` with `public_key_id` param and `x-api-key` header, merging `Application.get_env(:signaling_server, :signaling_admin_req_opts, [])` into the Req opts; verify a `Req.Test`-stubbed test asserts the path, param, and header
- [x] 1.2 Add `SignalingServer.Auth.SignalingAdminKey.fetch/1` — maps a 200 body with binary `key`/`algorithm` to `{:ok, key, algorithm}`, anything else to `{:error, "public key cannot be fetched"}`; verify stubbed tests for 200, non-200, and malformed bodies
- [x] 1.3 Add `SignalingServer.Auth.PublicKeyCache` — named-table ETS, 60s TTL, `lookup/1` evicts expired entries, `put/3` inserts; verify a test covering hit, miss, and expiry

## 2. Configuration

- [x] 2.1 In `runtime.exs`, load `SIGNALING_ADMIN_URL`, `SIGNALING_ADMIN_API_KEY`, and `SIGNALING_SERVER_HOST` via `System.fetch_env!` into `:signaling_server` app env, and remove the `jwt_public_key` config; verify `iex -S mix` fails to boot with any of the three unset and starts with all set (via `dotenv -e .env`)
- [x] 2.2 Update `.env.example` and `.env.test.example` — add the three new vars, drop `JWT_PUBLIC_KEY`; keep `JWT_PRIVATE_KEY`/`JWT_PUBLIC_KEY` only if test minting still needs the throwaway pair (verify: `.env.test` docs match `SharedLinkTokenHelper` usage)
- [x] 2.3 Supervise `SignalingServer.Auth.PublicKeyCache` in `Application.start/2` before the Endpoint; verify `mix compile` and app boot succeed

## 3. Token verification and channel

- [x] 3.1 Rewrite `SignalingServer.SharedLink.Token.verify/2` — `Joken.peek_header` extracts a binary `kid` (else `:unauthorized`), key resolves via `PublicKeyCache` then `SignalingAdminKey.fetch/1` (caching hits only), `Joken.verify_and_validate` runs with the fetched key and declared algorithm, and claims must satisfy: `topic_prefix == "shared_link_conference"`, `topic_postfix ==` the passed suffix, `topic_postfix == application_id <> "/" <> shared_link_id`, binary `application_id`/`shared_link_id`, integer `participant_id`, `host ==` configured server host, present unexpired `exp`; verify `token_test.exs` rewritten for the new flow passes (kid minting, Req stub, wrong-host/wrong-postfix/no-kid/legacy-token rejections)
- [x] 3.2 Update `SharedLinkTokenHelper` — `mint/2` signs with a `kid` header and `valid_claims/2` emits the new claim shape (`topic_prefix` without colon, `topic_postfix`, `application_id`, `shared_link_id`, `host`); verify helper supports the tests above
- [x] 3.3 Update `SharedLinkChannel` — pattern-match `"shared_link_conference:" <> conference_id`, pass it to `Token.verify/2` and `ChannelState`, rename the `shared_link_id` assign to `conference_id`; verify `channel_state.ex` needs no change beyond callers (room key and PubSub topic already derive from the passed key)

## 4. Channel tests and end-to-end check

- [x] 4.1 Update `shared_link_channel_test.exs` — join topics become `shared_link_conference:<app_id>/<link_id>`, tokens carry the new claims; verify a test shows `app-1/abc` and `app-2/abc` land in isolated conferences
- [x] 4.2 Run `dotenv -e .env.test mix precommit` and fix any pending issues; verify it exits clean
