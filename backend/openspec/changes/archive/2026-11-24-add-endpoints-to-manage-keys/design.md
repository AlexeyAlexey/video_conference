# Design

## Context

The portal router already has `scope "/api/application",
VideoConferenceWeb.StreamServerAdminPortal.Applications` piped through
`[:api, ApiKeyAuth]`, serving `connection-info` and
`available-countries` to `aak_` credentials. `ApiKeyAuth` assigns
`conn.assigns.api_credential` as `{:application, %ApiKey{}}` for `aak_`
secrets, and `Applications.authenticated_application/1` resolves that
to the enabled application or rejects. All six key mutations already
exist in `Applications` with their event semantics; the portal
`StreamServerPublicKeysLive` is their only caller today.

## Goals / Non-Goals

**Goals:**

- Expose the existing key mutations to `aak_` holders, scoped to their
  own application.
- Keep every guarantee the portal mutations have: `external_id`
  idempotency, event append in the same transaction, soft delete.

**Non-Goals:**

- No changes to the record, schema, changesets, or event payloads.
- No admin-session routes or LiveView changes.
- No `ssak_` access — stream servers keep the read-only
  `/api/stream-server/public-key` endpoint.

## Decisions

- **RPC-style routes.** `POST /api/application/public-keys/<op>` for
  `add | enable | disable | remove | rename | change-description`, plus
  `GET /api/application/public-keys` for the listing — `key_id` travels
  in the body like every other param. Chosen over REST-style
  `PATCH/DELETE .../public-keys/:id` because the ops don't map cleanly
  to HTTP verbs (rename vs. change-description vs. enable/disable all
  "update" different fields), and one uniform `POST <op>` shape keeps
  the controller's per-op param validation symmetric.

- **Application-scoped fetch in the context.** Add
  `Applications.get_stream_server_public_key(application_id, key_id)`
  returning `{:error, :not_found}`, filtering on
  `application_id` and `is_nil(deleted_at)` — mirroring
  `get_enabled_stream_server_public_key/2` minus the `enabled` clause.
  The controller calls it before every `key_id` mutation so a foreign
  or removed key is a uniform 404. Alternative rejected: fetch by bare
  id then compare `application_id` — same result, but makes ownership
  an afterthought at each call site instead of part of the lookup.

- **Reuse the existing mutations unchanged.** `enable/disable/remove`
  take the fetched record's id (remove takes the struct); their
  `optimistic_lock` + event `Multi` semantics are exactly what the spec
  asks for. Enable/disable are deliberately idempotent: a redundant
  call still performs the update, appends its event, and returns 200 —
  no no-op special-casing, no 409.

- **`public_key` param maps to the `key` attr.** The API names the
  field `public_key` (clearer to callers, and `key` alone reads like
  the API credential); the controller renames it before calling
  `create_stream_server_public_key/1`, which also receives
  `application_id` from the credential — never from params.

- **Validation at the controller edge.** Required params are checked
  per op in the controller (`public_key`, `algorithm`, `enabled`,
  `external_id` for add; `key_id` everywhere; `name`/`description`
  presence for rename/change-description — empty values pass through
  and `cast` normalizes `""` to nil). Malformed UUIDs, non-boolean
  `enabled`, and missing params are 400; changeset errors from create
  (e.g. unsupported `algorithm`) surface as 422 with the changeset
  error detail, matching how the portal treats validation errors.

## Risks / Trade-offs

- [An `aak_` holder can rotate keys out from under live stream
  servers] → Accepted: the credential holder owns the application's
  keys by design; rotation is the point of the endpoint.
- [No-op enable/disable appends a duplicate event] → Accepted; event
  consumers already tolerate repeated events on a stream since
  `lock_version` disambiguates ordering.
- [Param injection of `application_id` or `external_id` ownership] →
  The controller builds create attrs explicitly from params plus the
  credential's `application_id`; stray params are ignored, never cast
  blindly.

## Migration Plan

Additive only: new routes, new controller, one new read function in
`Applications`. No data migration; rollback is reverting the deploy.
