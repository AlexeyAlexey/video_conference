# Design

## Context

See proposal.md — Why. The portal serves signing keys at
`GET /signaling-server-admin/api/public/signaling-server/public-key?id=<uuid>`
under an `:api`-only scope with no `ApiKeyAuth` plug; the controller
explicitly ignores `X-API-Key`. Responses are flat:
`%{id, key, algorithm}`.

The backend runs two admin portals whose public-key endpoints are
byte-for-byte identical controllers over the **same** `signing_keys`
table (no portal discriminator on the rows), so either URL resolves the
same `kid`s today.

## Goals / Non-Goals

- Goals: make key fetch work against the real route; remove the
  `X-API-Key` header and the `SIGNALING_ADMIN_API_KEY` env var.
- Non-goals: changing `kid` semantics (still used verbatim),
  `PublicKeyCache` behavior, or `SharedLink.Token.verify/2`. The
  backend portals and `stream_server` are out of scope.

## Decisions

- **Call the signaling portal's endpoint, not the stream portal's
  twin.** `GET …/api/public/signaling-server/public-key` and
  `GET /stream-server-admin/api/public/stream-server/public-key` are
  interchangeable today only because both `SigningKeys` contexts read
  one shared table. Shared-link join JWTs are minted by
  `SignalingServerAdminPortal.SigningKeys`, and the signaling portal
  manages this server — if the key stores ever diverge, only this
  pairing keeps resolving. `SIGNALING_ADMIN_URL` and the
  `Signaling*` module names stay meaningful and unchanged.
- **Send `id`, not `public_key_id`, and keep `kid` verbatim.** The
  server does not validate `kid` format — it forwards whatever the
  token carries and lets the portal decide resolvability. The portal's
  format rule (today: `id` must cast to a UUID because
  `signing_keys.id` is a `:binary_id` PK) is its own contract and can
  change without touching this codebase.
- **Drop the API key config entirely rather than keep
  `SIGNALING_ADMIN_API_KEY` unused.** The endpoint authenticates
  nothing; a kept env var would misrepresent the request as
  authenticated and keep a required boot variable alive for zero
  effect. If the portal later protects the route, the credential
  mechanism returns with that work.

## Risks / Trade-offs

- [Deployments still exporting `SIGNALING_ADMIN_API_KEY`] → harmless:
  the var becomes unused; removing it from env files in this change
  keeps fresh setups clean.
- [Portal `id` handling may change (e.g. non-UUID kids)] → nothing
  changes here; the server already forwards `kid` verbatim and maps
  any portal failure to `"public key cannot be fetched"`.
- [Portal adds auth back later] → reintroduce a credential mechanism
  as part of that change; until then there is nothing to rotate.

## Migration Plan

Single deploy: update code and drop the env var together — the portal
endpoint is already live and unauthenticated, so there is no ordering
constraint. Rollback is a revert; if reverted, the env var must be
restored too.
