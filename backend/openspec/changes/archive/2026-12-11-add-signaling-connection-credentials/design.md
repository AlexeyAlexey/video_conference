# Design

## Context

`TelephoneSwitchboard.SharedLinks.ConnectionCredentials` already mints a per-request integer `participant_id` (`System.unique_integer`) and per-stream-type JWTs signed by the DB-backed stream-service key. The sibling `signaling_server` verifies `shared_link_conference:<link_id>` joins against a single static `JWT_PUBLIC_KEY` env var — it requires an integer `participant_id` (commit `fbf0f48`), `topic_prefix`, `shared_link_id`, and unexpired `exp` (`SignalingServer.SharedLink.Token`).

See proposal.md — Why.

## Goals / Non-Goals

**Goals:**

- `signaling_server_opts` in the credentials response — a `uri`/`topic`/`token` map carrying the `ws://` socket endpoint, the channel topic, and the join JWT.
- New `VideoConference.Signaling` context owning token minting: `Signaling.SharedLink` (facade) → `Signaling.SharedLink.ConnectionCredentials.execute(link_id:, participant_id:)`, backed by `Signaling.AuthToken` (Joken signer, env PEM).
- Env config: `SIGNALING_SERVER_URL`, `SIGNALING_SERVER_PRIVATE_KEY`.

**Non-Goals:**

- Frontend consumption of the new field.
- `kid`-aware key rotation — single static env key, matching the verifier.
- Phone-call or other topic prefixes — `shared_link_conference:` only.
- Reusing the DB-backed `StreamService.self_signing_parameters` (rejected — see D1).

## Decisions

### D1: Dedicated env key, not the stream-service signing key

`SIGNALING_SERVER_PRIVATE_KEY` is independent of `StreamService.self_signing_parameters` (DB, encrypted, `kid = app_id/key_id`). The verifier ignores `kid` and checks a single static key, so env config is simpler and decouples signaling credentials from stream-service key lifecycle. The backend normalizes literal `\n` escapes in the PEM (dotenv convention), mirroring the verifier's `normalize_pem/1`.

Alternatives considered: `self_signing_parameters` (rejected — drags DB/decrypt/kid machinery into a contract that doesn't need it; the signaling design doc's "stream-service signing key" remark predates the dedicated-key decision).

### D2: `participant_id` minted in the switchboard pipeline, passed down

`provide_credentials` already mints `participant_id` before building stream creds. It calls `Signaling.SharedLink.connection_credentials(link_id:, participant_id:)` and merges the result, so the signaling claim, the stream `auth_token` claims, and the response field all carry the same integer. The verifier requires `is_integer`, and `System.unique_integer` fits directly — no conversion at the claim boundary.

Alternative (signaling mints its own id) rejected — decouples roster identity from stream identity, so clients can't correlate `participant_joined`/`audio_muted` events with media frames.

### D3: Opts shape — `%{"uri" => url <> "/websocket", "topic" => topic, "token" => jwt}`

`SIGNALING_SERVER_URL` carries the socket base including path (e.g. `ws://host:port/socket`); the app appends Phoenix's fixed `/websocket` transport path for `uri`. `topic` is `shared_link_conference:<link_id>` and `token` is the join JWT, so a `phoenix.js`-style client can connect to `uri` and join `topic` with `%{token: jwt}` directly — the `token` key matches the channel's `join` payload key. Mirrors `switchboard_#{type}_uri` (`url/type?auth_token=jwt`) in being self-contained credentials.

Alternative (single `signaling_server_uri` with `?token=` query param) rejected — clients need `uri`/`topic`/`token` split out to drive the channel join.

Alternative (embed `/websocket` in the env var) rejected — keeps the transport path a code-level constant (fixed path for now per the contract), config carries only deployment identity.

### D4: Token minting mirrors `TelephoneSwitchboard.AuthToken`, minus kid

`Signaling.AuthToken` uses `use Joken.Config` + `generate_claims/1`, giving `exp` with the default ~2h TTL — adequate since reconnects reuse the same token while valid. Signer: `Joken.Signer.create("RS256", %{"pem" => pem})`, no `kid` header (verifier ignores it; nothing to resolve it against).

### D5: Fail closed — `service_unavailable`

Missing `SIGNALING_SERVER_URL` or missing/unusable `SIGNALING_SERVER_PRIVATE_KEY` surfaces as `{:error, :service_unavailable}` → HTTP 503, matching the existing `self_credential`/`self_signing_parameters` failure contract. Config lives in `runtime.exs` top level (all envs); dev/test values come from `dotenv -e` env files. `.env.test` reuses the throwaway private key committed as `JWT_PRIVATE_KEY` in `signaling_server/.env.test` — its public half is that repo's `JWT_PUBLIC_KEY`, so backend-minted test tokens verify against signaling's committed test config.

### D6: `Signaling` is its own context, not nested in `TelephoneSwitchboard`

The user-facing API is `Signaling.SharedLink.connection_credentials/1` delegating to `Signaling.SharedLink.ConnectionCredentials` — the same facade → executor shape as `TelephoneSwitchboard.SharedLinks`. Signaling is a separate service boundary (separate deployable, separate key, separate failure domain) so it gets a separate context even though the switchboard pipeline is its only caller today.

## Risks / Trade-offs

- [Env key diverges from signaling design doc's stream-service-key assumption] → verifier only checks a static public key, so either works; the doc drift is noted for the signaling repo, no code impact.
- [Static key in env; rotation requires coordinated restart of both services] → acceptable for single-key deployment; `kid`/JWKS lookup is the documented upgrade path if rotation is needed.
- [~2h default `exp` TTL on join tokens] → long-lived conferences rely on joins happening within TTL; a dedicated shorter/longer TTL can be added later without contract change since `exp` is opaque to the client.
- [Duplicate joins reuse one token in multiple tabs] → handled verifier-side via monitor-ref refcounting (`participant_left` only on last disconnect); no issuer-side concern.

## Migration Plan

New feature; no data migration. Deploy = generate an RSA key pair, set `SIGNALING_SERVER_PRIVATE_KEY` (escaped PEM) + `SIGNALING_SERVER_URL` on the backend, set the public half as `JWT_PUBLIC_KEY` on the signaling server. Rollback = revert; the response gains a field, which existing clients ignore.
