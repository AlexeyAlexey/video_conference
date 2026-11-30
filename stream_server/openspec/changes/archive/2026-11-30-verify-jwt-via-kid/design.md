# Design

## Context

`AuthUserConnection.auth/1` today extracts a `host` claim from the JWT
payload, maps it through `TrustedHost` (a hardcoded name → endpoint
table) and `HostPublicKey.fetch/1` (reads `JWT_LOCAL_HOST_PUBLIC_KEY`
from env), then verifies RS256. The backend's
`sign-conference-credentials-with-signing-key` change already signs
conference tokens with per-application keys, stamps
`kid: "application_id/key_id"` in the protected header, and drops the
`host` claim. The portal endpoint
`GET /stream-server-admin/api/stream-server/public-key` (forwarded to
the portal router, behind `ApiKeyAuth`) serves the key; only `ssak_`
credentials may call it, and the stream server must be assigned to the
application.

The project has no HTTP client dependency; the monorepo convention is
`Req`. `Joken.peek_header/1` (locked joken 2.6.2) decodes a JWT's
protected header without verifying it.

## Goals / Non-Goals

**Goals:**

- Verify every connection JWT against the portal-published key its
  `kid` header selects, using the key's declared algorithm.
- Keep per-connection key fetch cheap: 60s ETS cache, success-only.
- Isolate PubSub rooms per application via `application_id/` prefix.
- Testable without a running portal (`Req.Test` stubs).

**Non-Goals:**

- Backward compatibility with `host`-claim / env-var-key tokens.
- Any `phone_call` credential path.
- Cache stampede control (concurrent miss fetches are idempotent).
- Key rotation policy on the portal side (opaque to this service).

## Decisions

### Extract `kid` with `Joken.peek_header/1`, not manual decode

`peek_header` returns `{:ok, %{"kid" => ...}}` without signature
verification — exactly the unverified read the pipeline needs. The
current `extract_host` uses `Base.decode64!` on the payload, which is
the wrong alphabet for JWTs (base64url); `peek_header` sidesteps that
bug class entirely. Split is `String.split(kid, "/", parts: 2)`
pattern-matched to `[app_id, key_id]` — per decision, **no format
validation**: the portal 400s on non-UUID params and that maps to a
fetch failure, so client-side checks would only duplicate the error.

### Portal client module: `StreamServer.Auth.StreamAdminKey`

`fetch(app_id, key_id)` issues:

```
GET {STREAM_ADMIN_URL}/stream-server-admin/api/stream-server/public-key
    ?application_id=<app_id>&public_key_id=<key_id>
    X-API-Key: {STREAM_ADMIN_API_KEY}
```

`STREAM_ADMIN_URL` is the backend **base URL** (e.g.
`http://localhost:4000`) — the `/stream-server-admin/api/...` path is
a code constant, since portal routing is backend-internal and
shouldn't leak into ops config. `Req.get` (non-bang) returns
`{:ok, %{status: 200, body: %{"key" => key, "algorithm" => alg}}}`;
every other status and transport failure maps to
`{:error, "public key cannot be fetched"}`. Body shape guards:
require both `key` and `algorithm` binaries, else same error.

Env vars are read at fetch time (`System.fetch_env!/1`), matching how
`HostPublicKey` reads env today — keeps `mix test` working without a
populated portal env since `Req.Test` stubs bypass the network anyway.

### HTTP client: `Req` (monorepo standard) + `Req.Test` for tests

Backend AGENTS.md mandates Req over `:httpc`/`:tesla`/`:httpoison`.
`Req.Test` lets tests plug-stub the portal response per `kid` — no
Bypass, no real HTTP. The stub is wired via Req's `plug` option from
test config or per-request, whichever keeps `StreamAdminKey` code free
of test branches: pass `plug: {Req.Test, stub_name}` through
`Application.get_env(:stream_server, :stream_admin_req_opts, [])`
merged into the request options — the prod default is `[]`, the test
env sets the stub.

### Cache: `StreamServer.Auth.PublicKeyCache` — GenServer-owned named ETS

- Table `:named_table, :public, read_concurrency: true`, owned by a
  tiny GenServer added to `StreamServer.Application` children (before
  `Wtransport.Supervisor`; auth can't run before it exists anyway, but
  ordering keeps intent clear).
- Entry: `{kid, pem, algorithm, fetched_at_monotonic_ms}`.
- `lookup/1` runs in the **caller** process (public table): hit within
  TTL returns `{:ok, key, algorithm}`; expired entry is deleted and
  treated as a miss. Lazy expiry — no sweeper process needed; stale
  rows are reclaimed on next miss.
- `put/3` inserts after a successful fetch, direct `:ets.insert` —
  concurrent misses may double-fetch, writes are idempotent.
- TTL = 60s module attribute (`@ttl_ms 60_000`). Not env-configurable
  — it's a revocation-latency bound, not a tuning knob.
- Failures are never inserted, so a portal flap doesn't poison the
  cache.

### `AuthToken.verify_token/3` takes the algorithm

Mirror the backend's `verify_token/3`:
`Joken.Signer.create(algorithm, %{"pem" => public_key})`. `kid`
claims the algorithm implicitly through the key record — no `alg`
trust needed from the token header itself (also avoids alg-confusion
downgrade: the portal-declared algorithm wins, the JWT `alg` header is
ignored for signer construction).

### Pipeline shape

```elixir
with :ok <- check_if_auth_token_present(token),
     {:ok, {app_id, key_id}} <- extract_kid(token),
     {:ok, key, algorithm} <- cached_or_fetch(app_id, key_id),
     {:ok, claims} <- AuthToken.verify_token(token, key, algorithm),
     {:ok, room_id} <- select_room_id(claims),
     {:ok, participant_id} <- select_participant_id(claims),
     {:ok, stream_type} <- select_stream_type(claims) do
  {:ok, %{room_id: app_id <> "/" <> room_id, ...}}
end
```

`room_id` namespacing happens at the end, so PubSub topics are always
`application_id/...` — downstream (`StreamHandler`, `ConnectionHandler`)
treats `room_id` as opaque, no other code touches it.

Error strings keep the existing style; the `host`-era errors
("host is not trusted") disappear in favor of
`"kid is missing or malformed"` / `"public key cannot be fetched"`,
mapped through the same `else` whitelist + `"unexpected error"`
fallback.

### Deletions and docs

`TrustedHost` and `HostPublicKey` are fully replaced — deleted, not
kept as fallback. `.env*` files swap `JWT_LOCAL_HOST_*` for
`STREAM_ADMIN_URL` + `STREAM_ADMIN_API_KEY`. `AGENTS.md` auth-flow
section updated.

## Risks / Trade-offs

- Portal outage → all new connections fail auth → Mitigation: 60s
  cache bridges short blips for known `kid`s; acceptable hard
  dependency (auth needs key truth anyway).
- `ssak_` credential misassigned → 403 on every fetch → Mitigation:
  deployment checklist; log the portal status body at error level so
  misconfiguration is diagnosable.
- 60s revocation lag for disabled keys → accepted per the short-TTL
  decision; revocation is rarely time-critical at minute scale.
- `participant_id` claim still must be an integer and `room_id` still
  required — claim validation is unchanged, so backend issuers stay
  contract-compatible.
- `Req` pulls finch/mint into the release → standard Phoenix-adjacent
  deps, no operational burden.
