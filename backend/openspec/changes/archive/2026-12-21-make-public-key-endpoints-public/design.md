# Design

## Context

Both admin portals expose a `GET .../api/<server-type>/public-key`
endpoint that resolves a JWT `kid` to the signing key's public
material. Each sits in a `pipe_through [:api, ApiKeyAuth]` scope and
additionally restricts credentials in-controller (`ssak_`-only on the
stream portal, `sigak_`-only on the signaling portal). The returned
data is public material — the `kid` is already visible to anyone
holding a join JWT. See proposal.md for motivation.

Both portal routers are reached via `forward` from the main router, so
paths inside them are written stripped
(`/api/public/stream-server/public-key`, yielding
`/stream-server-admin/api/public/stream-server/public-key`
publicly).

## Goals / Non-Goals

**Goals:**
- Both public-key endpoints reachable with no credentials.
- Symmetric structure across the two portals.
- Stream-server controller normalized to the four-file JSON API
  pattern the signaling side already uses.

**Non-Goals:**
- Adopting real JWKS format (`{keys: [{kty, kid, x5c, ...}]}`) — the
  response stays a flat `%{id, key, algorithm}` object.
- Any rate-limiting / caching layer for the public endpoint.

## Decisions

### `Public` namespace over `*PublicController` suffix

Modules become
`...Portal.Public.PublicKeyController` (+ `PublicKeyJSON`,
`PublicKeyValidations`, `PublicKeyErrorJSON` siblings) in
`controllers/public/`, with a matching router scope:

```elixir
scope "/api/public", VideoConferenceWeb.StreamServerAdminPortal.Public do
  pipe_through [:api]

  get "/stream-server/public-key", PublicKeyController, :show
end
```

Rationale: `PublicKeyPublicController` stutters — "public" would do
double duty as domain noun and unauthenticated-marker. A `Public`
namespace mirrors the `/api/public/` URL segment and leaves room for
future public endpoints. Alternative rejected: the flat
`*PublicController` convention used by `SharedLinkPublicController`
in the main app — consistent, but produces the awkward name here.

### Insert a `/api/public/` segment, keep the audience segment (breaking)

The old `/api/<server-type>/public-key` paths become
`/api/public/<server-type>/public-key`. `public/` marks the auth-free
subtree like `/conference/public/...` does in the main app, while the
audience segment (`stream-server`, `signaling-server`) is preserved —
it still names the intended caller, matching the
`/api/application/...` authenticated endpoints. Alternative rejected:
`/api/public/public-key` — shorter, but drops the audience taxonomy
for cosmetic gain.

### Ignore `X-API-Key` entirely

The route lives outside the `ApiKeyAuth` pipeline, so a stale or
bogus header is simply never read — same semantics as a JWKS
endpoint. Alternative rejected: still run `ApiKeyAuth` and reject
invalid credentials — adds a failure mode for zero security benefit
(the payload is public).

### Normalize the stream-server controller to the four-file pattern

The signaling controller already splits into
controller/JSON/Validations/ErrorJSON; the stream one is
self-contained (inline `validate_params`, `error/2`). While moving it
into `Public`, extract the same three siblings so both portals are
structurally identical. The `show` pipeline drops its first step (the
credential-tuple match) and becomes:

```elixir
with :ok <- PublicKeyValidations.validate(params),
     {:ok, key} <- SigningKeys.get_enabled_signing_key(params["id"]) do
  render(conn, :show, key: key)
else
  {:error, status} -> error(conn, status)
end
```

### Rename `public_key_id` to `id` in params and response

The contract becomes `?id=<uuid>` → `%{id, key, algorithm}`. Rationale:
the path already breaks, so the rename costs nothing extra client-side,
and `id` is unambiguous — the endpoint has exactly one id to talk
about. Alternative rejected: keep `public_key_id` — self-documenting,
but verbose for a single-param endpoint whose resource is already
named "public key".

## Risks / Trade-offs

- **Old-path callers get 404** → update remote stream/signaling server
  configs in lockstep with the deploy: new URL, `public_key_id` → `id`
  in the query param and parsed body; `key`/`algorithm` fields are
  unchanged and dropping `X-API-Key` is optional.
- **Key-existence oracle (200 vs 404)** → negligible: `kid` is already
  visible in every join JWT; only enabled keys resolve.
- **Unauthenticated endpoint is a DoS surface** → it is a single
  indexed SQLite read, strictly cheaper than the previous path which
  paid a bcrypt verify per call.
- **Portal `Public` namespace diverges from main-app
  `*PublicController` convention** → accepted trade-off for a cleaner
  module name; the main app could adopt the same namespace later if it
  grows more public endpoints.

## Migration Plan

1. Deploy backend with the new routes; old routes return 404.
2. Update remote server configs to the new URL and rename
   `public_key_id` → `id` in the query param and response parsing;
   dropping `X-API-Key` is optional (ignored).
3. Rollback: revert the deploy — no data or schema changes involved.

## Open Questions

None.
