# Design

## Context

The backend issuer (`SharedLinkConnectionCredentials.join_token/7`) signs
join JWTs with the portal's first enabled `SigningKeys.SigningKey`: `kid`
= the key's record id, `alg` = the key's `algorithm`, and claims
`topic_prefix`, `topic_postfix` (`<application_id>/<shared_link_id>`),
`shared_link_id`, `participant_id`, `application_id`, `host`, `exp`. The
public half is served to `sigak_` credentials at
`GET /signaling-server-admin/api/signaling-server/public-key?public_key_id=<id>`.

The stream server already implements the identical consumer side — this
design ports `StreamServer.StreamAdminAPI`, `Auth.StreamAdminKey`, and
`Auth.PublicKeyCache` almost verbatim, minus the `AdminApiKey` file-rotation
GenServer (env-only here by decision).

## Goals / Non-Goals

**Goals:**

- `kid`-driven key resolution: cache → portal fetch → verify with the
  portal-declared algorithm.
- New claim contract including the `host` self-binding check.
- Conference isolation per application via the namespaced topic suffix.

**Non-Goals:**

- API-key file rotation (`*_API_KEY_FILE`) — env-only.
- Supporting pre-kid tokens or keeping `JWT_PUBLIC_KEY`.
- Changing roster semantics, events, or `Participant` handling.

## Decisions

- **Module layout mirrors stream_server**: `SignalingServer.SignalingAdminAPI`
  (thin Req client, `@public_key_path`), `SignalingServer.Auth.SignalingAdminKey`
  (`fetch/1` → `{:ok, key, algorithm}`), `SignalingServer.Auth.PublicKeyCache`
  (named-table ETS, 60s TTL, supervised in `Application`). Symmetry keeps
  the two servers diff-able.
- **API key is a plain env read**: `SIGNALING_ADMIN_API_KEY` loaded into
  app config at runtime — no GenServer, no re-read loop. Alternative
  considered: port `AdminApiKey` verbatim for rotation support; rejected —
  the user chose env-only simplicity.
- **Required envs fail at boot**: `SIGNALING_ADMIN_URL`,
  `SIGNALING_ADMIN_API_KEY`, `SIGNALING_SERVER_HOST` resolved with
  `System.fetch_env!` in `runtime.exs` into app config. A signaling server
  that cannot authenticate joins is useless — crash loudly rather than
  reject every join. `.env.example` / `.env.test.example` gain the vars;
  `JWT_PUBLIC_KEY` (and `JWT_PRIVATE_KEY`) leave.
- **`Token.verify(jwt, topic_postfix)`**: same arity, second arg becomes
  the full captured suffix. Claim checks: `topic_prefix ==
  "shared_link_conference"` (no colon — the issuer emits `channel_name`
  bare), `topic_postfix ==` the joined suffix **and** `== application_id
  <> "/" <> shared_link_id`, binary `application_id`/`shared_link_id`,
  integer `participant_id`, `host == configured server host`. Checking
  postfix against the recomposed claims binds the three fields together —
  a token minted for `app-2/abc` cannot be replayed as `app-1/abc` claims.
- **Conference key = topic suffix**: `SharedLinkChannel` matches
  `"shared_link_conference:" <> conference_id` and passes it through;
  `ChannelState` is unchanged mechanically — the suffix is already
  `application_id/shared_link_id`, so room registration and the PubSub
  broadcast topic `shared_link_conference:<suffix>` namespace correctly
  for free. The channel assigns rename `shared_link_id` → `conference_id`
  for honesty.
- **Verification order**: `peek_header(kid)` → `cache/fetch` →
  `Joken.verify_and_validate` (exp config as today) → claim checks. The
  portal is never contacted for kidless or non-binary-kid tokens.
- **Test seam**: `:signaling_admin_req_opts` app env merged into the Req
  call; tests stub `plug: {Req.Test, stub}, retry: false` — identical to
  stream_server's `stream_admin_req_opts`. `SharedLinkTokenHelper` mints
  with a `kid` header (`Signer.create(alg, jwk, %{"kid" => kid})`) and
  the new claim shape; `.env.test` supplies the three envs plus a
  `SIGNALING_SERVER_HOST` the helper echoes into `host` claims.

## Risks / Trade-offs

- [Portal unreachable → every join with a cold kid fails] → ETS cache
  covers warm kids; the portal is a hard dependency either way (no
  offline verification path exists without shipping public keys).
- [Disabled/rotated key keeps verifying up to 60s] → Accepted TTL; same
  value as stream_server for consistent semantics.
- [`SIGNALING_SERVER_HOST` misconfigured vs the portal's registered
  `server.host` → all joins rejected] → documented alongside the env;
  the value must be byte-identical to what the portal directory holds.
- [Hard cut strands in-flight old tokens] → Bounded by ~1h `exp`;
  coordinated deploy with the issuer, same posture the stream side took.

## Migration Plan

1. Set `SIGNALING_ADMIN_URL`, `SIGNALING_ADMIN_API_KEY` (a `sigak_`
   credential), `SIGNALING_SERVER_HOST`; remove `JWT_PUBLIC_KEY`.
2. Deploy backend issuer + this server together; old tokens age out
   within their `exp`.
3. Rollback = redeploy previous revision with `JWT_PUBLIC_KEY` restored —
   new-format tokens would fail there, so rollback is only clean if the
   issuer also rolls back.
