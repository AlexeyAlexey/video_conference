# Design

## Context

See proposal.md — Why. The scope to remove lives entirely under the
`VideoConference.AdminPortal` namespaces: the `AdminPortal.StreamServers`
context (`stream_servers.ex` + `stream_servers/{stream_server,public_stream_server_key,key_encryption}.ex`),
the `StreamServersLive` / `PublicStreamServerKeysLive` LiveViews, their
`/admin/stream-servers*` routes (both the `live` routes and the
`/admin`-prefixed mirror routes required for LiveView route resolution behind
`forward "/admin"`), the "Stream servers" sidebar group in
`admin_components.ex`, and the `stream_servers` / `public_stream_server_keys`
tables in the main repo.

The only outside consumer inside the codebase is `AdminPortal.StreamService`
(and its `StreamServiceAppApiKey` schema), which calls
`AdminPortal.StreamServers.KeyEncryption` to encrypt `aak_` API key secrets
at rest. `VideoConference.StreamServers.Countries` is also referenced by the
removed code but is shared with `StreamServerAdminPortal`, so it stays.

## Goals / Non-Goals

**Goals:**
- Delete the whole `AdminPortal.StreamServers` scope (context, schemas,
  LiveViews, routes, nav items, tests, fixtures) and its two tables.
- Keep `AdminPortal.StreamService` fully working, including encrypted-at-rest
  API key secrets.

**Non-Goals:**
- No changes to `VideoConference.StreamServerAdminPortal` (portal repo,
  router, LiveViews, events) — it already provides the replacement workflows.
- No changes to `VideoConference.StreamServers.Countries`, `known_hosts`, or
  `stream_service` behavior beyond the alias update.
- No data migration of old `stream_servers` / `public_stream_server_keys`
  rows into the portal database — the tables are dropped.

## Decisions

### D1: Relocate `KeyEncryption` under `StreamService`, keep its behavior byte-identical

Move `key_encryption.ex` to
`lib/video_conference/admin_portal/stream_service/key_encryption.ex` and
rename the module to `VideoConference.AdminPortal.StreamService.KeyEncryption`,
then update the aliases in `stream_service.ex` and
`stream_service_app_api_key.ex`.

- Why under `StreamService`: after the removal it has exactly one consumer, so
  keeping it inside the consuming context preserves cohesion and avoids a
  homeless `AdminPortal.KeyEncryption` module.
- Why byte-identical: the app-env key
  `config :video_conference, :stream_server_keys, encryption_secret:`
  (env `SECRET_KEY_TO_ENCRYPT_PRIVATE_KEY`) and the SHA-256 purpose-derived
  keys determine the ciphertext format. Changing either would make every
  stored `aak_` secret undecryptable. The config key name is kept as-is even
  though it mentions "stream_server_keys" — renaming it would break existing
  deployments for zero functional gain.
- Alternative considered: moving it up to `VideoConference.AdminPortal.KeyEncryption`
  as a generic admin crypto module — rejected as premature; there is no
  second consumer today.

### D2: Drop tables with a new migration, child table first

Add one migration (e.g.
`DropStreamServersAndPublicStreamServerKeys`) that executes
`drop table(:public_stream_server_keys)` before `drop table(:stream_servers)`
because `public_stream_server_keys.stream_server_id` references
`stream_servers` (`on_delete: :delete_all`). Indexes are dropped implicitly
with their tables. Existing create migrations stay untouched for history.

### D3: Remove routes and LiveViews together, including mirror routes

`VideoConferenceWeb.AdminPortal.Router` carries each admin LiveView twice:
once as `live "/stream-servers/..."` and once as the `/admin/...` mirror used
for `route_info` resolution behind `forward "/admin"`. Both sets must go —
leaving a mirror route pointing at a deleted LiveView breaks compilation, and
leaving only the inner route would re-expose the removed pages under wrong
paths.

### D4: Remove nav markup, not just links

The sidebar renders "Stream servers" as a group containing the
`sidebar-stream-servers-link` and the `sidebar-public-keys-link` sub-item
(admin_components.ex). The whole group is removed; "Stream Service" with its
"Apps"/"API Keys" sub-items stays.

## Risks / Trade-offs

- [Existing deployments lose `stream_servers` / `public_stream_server_keys`
  rows] → Documented as BREAKING in the proposal; the replacement workflow
  lives in the stream server admin portal. No automated data copy is
  provided — rows still needed must be re-created there.
- [Some forgotten caller of `AdminPortal.StreamServers` compiles against a
  deleted module] → `mix precommit` compiles with warnings as errors; the
  task list includes a repo-wide reference check before deletion.
- [Stale `SECRET_KEY_TO_ENCRYPT_PRIVATE_KEY` naming confuses operators] →
  Accepted; the env var now serves Stream Service secret encryption only, and
  renaming it would silently break decryption on deployments that still set
  the old name.
- [Down/rollback path] → Rolling back the drop migration recreates empty
  tables; row data is not recoverable. Treat the migration as one-way (the
  norm for destructive drops).

## Migration Plan

1. Relocate `KeyEncryption` under `StreamService` and update the two aliases —
  behavior unchanged, existing ciphertext still decrypts.
2. Delete the stream_servers context/schemas, LiveViews, routes, nav items,
  tests, and fixtures.
3. Add the drop-tables migration; run `mix ecto.migrate`.
4. Verify with `dotenv -e .env.test mix precommit` and a manual pass over the
  admin sidebar (no "Stream servers" group) and a 404/`unauthorized` response
  for `/admin/stream-servers`.

## Open Questions

_None._
