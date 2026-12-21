# Design

## Context

See proposal.md — Why. The portal serves signing keys at
`GET /stream-server-admin/api/public/stream-server/public-key?id=<uuid>`
under an `:api`-only scope with no `ApiKeyAuth` plug; the controller
explicitly ignores `X-API-Key`. Responses are flat:
`%{id, key, algorithm}`.

## Goals / Non-Goals

- Goals: make key fetch work against the real route; delete all API-key
  machinery (module, supervision child, env vars, `ssak_key` files).
- Non-goals: changing `kid` semantics (still used verbatim),
  `PublicKeyCache` behavior, or `AuthToken.verify_token/3`. The
  `signaling_server` repo is out of scope.

## Decisions

- **Drop the API key entirely rather than keep `STREAM_ADMIN_API_KEY`
  env-only.** The endpoint authenticates nothing; a kept header would
  misrepresent the request as authenticated and keep a GenServer,
  `:persistent_term`, and env config alive for zero effect. If the
  portal later protects the route, the credential mechanism returns
  with that work.
- **Send `id`, not `public_key_id`, and keep `kid` verbatim.** The
  stream server does not validate `kid` format — it forwards whatever
  the token carries and lets the portal decide resolvability. Any
  format rule the portal applies (today: `id` must cast to a UUID
  because `signing_keys.id` is a `:binary_id` PK) is its own contract
  and can change without touching this codebase.
- **`StreamAdminAPI` becomes a plain GET wrapper.** With no key
  resolution left, it keeps `base_url()` + `req_opts()` (test stubbing
  via `:stream_admin_req_opts` stays) and drops the `x-api-key`
  header and the `AdminApiKey` alias.

## Risks / Trade-offs

- [Portal adds auth back later] → reintroduce a credential mechanism as
  part of that change; until then there is nothing to rotate.
- [Deployments still exporting `STREAM_ADMIN_API_KEY*`] → harmless:
  the vars become unused; remove them from env files in this change so
  fresh setups never see them.
- [Portal `id` handling may change (e.g. non-UUID kids)] → nothing
  changes here; the stream server already forwards `kid` verbatim and
  maps any portal failure to `"public key cannot be fetched"`.

## Migration Plan

Single deploy: update code and drop the env vars together — the portal
endpoint is already live and unauthenticated, so there is no ordering
constraint. Rollback is a revert; if reverted, the env vars must be
restored too.
