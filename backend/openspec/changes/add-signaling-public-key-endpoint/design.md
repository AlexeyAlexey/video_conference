# Design

## Context

The signaling server admin portal mirrors the stream server admin portal. The
stream side already serves signing-key public material at
`GET /stream-server-admin/api/stream-server/public-key`
(`StreamServerAdminPortal.PublicKeyController`), backed by
`SigningKeys.get_enabled_signing_key/1`. The signaling side has the same
`SigningKeys` registry (minus that lookup), the same `ApiKeyAuth` plug shape
(`sigak_` → `{:signaling_server, key}`, `saak_` → `{:application, key}`), but
no `sigak`-consuming route yet — its only API scope is `/api/application`.

## Goals / Non-Goals

**Goals:**

- `GET /api/signaling-server/public-key?public_key_id=<uuid>` inside the
  signaling portal router, reachable publicly at
  `/signaling-server-admin/api/signaling-server/public-key`.
- Any enabled `sigak_` credential may fetch any enabled, non-deleted signing
  key's public half — keys are portal-global, so no assignment checks.
- `saak_` credentials, missing/malformed `public_key_id`, and
  missing/disabled/deleted keys map to 401/400/404 per the spec delta.

**Non-Goals:**

- Changing `ApiKeyAuth`, the credential format, or the signing key registry
  schema.
- A `saak_`-accessible variant; applications never need raw key material.
- Migrating the stream-side `PublicKeyController` to the four-piece pattern.

## Decisions

- **Port `get_enabled_signing_key/1` verbatim** from
  `StreamServerAdminPortal.SigningKeys` — the contexts are already near-identical
  and the lookup has the same contract (`{:error, :not_found}` for missing,
  disabled, or deleted; callers can't distinguish).
- **Four-piece controller layout** (`PublicKeyController` + `PublicKeyJSON` +
  `PublicKeyValidations` + `PublicKeyErrorJSON`) rather than a verbatim copy of
  the stream controller. The `json-api-controller-pattern` convention applies
  to new controllers, and the signaling portal's existing endpoint
  (`SharedLinkConnectionCredentials*`) already uses it. The stream controller
  predates the convention and inlines `json()`/error handling.
- **New top-level `scope "/"` block** piped through `[:api, ApiKeyAuth]` in the
  signaling router — the route is server-facing, not application-facing, so it
  does not belong in the existing `/api/application` scope. The controller
  authorizes by matching `conn.assigns.api_credential` on
  `{:signaling_server, _}`; `{:application, _}` maps to `:unauthorized`.

## Risks / Trade-offs

- [Divergent style between the two portals' public-key controllers] → The
  signaling side follows the documented new-endpoint pattern; a later cleanup
  can migrate the stream controller the same way.
- [Disabled/deleted keys leak existence via a distinct status] → Mitigated by
  spec: `get_enabled_signing_key/1` collapses missing, disabled, and deleted
  into a single 404.
