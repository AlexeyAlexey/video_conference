# Design

## Context

The signaling server admin portal recently gained signaling-server API
keys (`sigak_`): a `SignalingServers.ApiKey` schema, key functions on
the `SignalingServers` context, a shared `ApiKeySecret`
generate/hash/verify module, an `ApiKeyAuth` plug that dispatches on
the secret's `env_prefix` (only `"sigak"` today → `{:signaling_server,
key}`), and a `SignalingServerApiKeysLive` management page at
`/signaling-server-admin/signaling-servers/api-keys`. The `Applications`
context manages applications (non-unique names, immutable
`channel_name`, event-store emission on mutations). The stream portal
holds the older precedent this change mirrors: `Applications.ApiKey`
(`aak_`), an `ApiKeysLive` page, and an "API keys" sub-item under
"Applications" in its sidebar.

## Goals / Non-Goals

**Goals:**

- Persist and manage per-application API key credentials in the
  signaling portal, mirroring the stream portal's application keys.
- Issued keys authenticate through the existing `ApiKeyAuth` plug as
  `{:application, key}` credentials.
- UI parity with the portal's existing API keys page.

**Non-Goals:**

- Any endpoint that consumes the credential (a follow-up change adds
  the connection-credentials API).
- Default application/key seeding.
- Domain events on key mutations; key deletion.

## Decisions

### `saak_` env prefix

Application key secrets are generated as
`ApiKeySecret.generate("saak", prefix_id)` — "signaling application api
key". Alternatives: reusing the stream portal's `"aak"` works (separate
database, separate plug) but loses the leak-identification benefit of a
per-portal prefix; `"sig_aak"` is invalid because `_` is the secret's
field delimiter.

### Route `/signaling-server-admin/applications/api-keys`

Matches the portal's established `/<parent>/<page>` pattern from
`/signaling-servers/api-keys`. The stream portal's flat `/api-keys`
predates that pattern and was not copied. A
`/signaling-server-admin`-prefixed mirror route is added like every
portal LiveView route (LiveView channel mount resolves the public path
against the inner router).

### Filter options read "name (channel label)"

Application names are not unique in this portal (unlike the stream
portal), so bare names can collide in the dropdown; the channel label
disambiguates and is already humanized everywhere. The add-key modal
shows the application read-only in the same format. Residual ambiguity
(two apps sharing name and channel) is cosmetic only — the selection is
by id.

### Key functions on the `Applications` context

Same names as the stream portal (`list_api_keys`, `get_api_key!`,
`get_api_key_by_prefix`, `create_api_key`, `rename_api_key`,
`edit_api_key_description`, `enable_api_key`, `disable_api_key`,
`change_api_key`) — no clash because signaling-server keys live on the
`SignalingServers` context. `list_applications/1` gains a `:search`
option (`name` fragment match) for the searchable dropdown, mirroring
the stream portal.

### `ApiKeyAuth` recognizes `"saak"` now

The plug's `fetch_credential/2` gains a `"saak"` branch calling
`Applications.get_api_key_by_prefix/1`, and `credential_assign/2`
returns `{:application, key}`. Cost is one lookup branch; benefit is
that issued keys are real credentials immediately and the follow-up
endpoint change needs no auth work. The timing-safe miss
(`Bcrypt.no_user_verify/0`) applies to unknown prefixes unchanged.

### No event-store emission for key mutations

Both precedents (stream `aak_` keys, signaling `sigak_` keys) emit no
events. Key records are credentials consumed synchronously by
`ApiKeyAuth`, not directory state projected by event listeners, so the
`Multi` + `EventStore.append` ceremony buys nothing here. If a future
listener needs key lifecycle events, a dedicated change can add them.

### Schema and migration mirror `SignalingServers.ApiKey`

`application_api_keys` table: `binary_id` PK, `application_id`
references `applications` with `on_delete: :delete_all`, `name`,
`prefix`, `hashed_api_key`, `description`, `enabled`, `lock_version`,
timestamps; unique indexes on `prefix` and
`(application_id, hashed_api_key)`. The `ApiKey` schema reuses the same
changeset trio (`name_changeset`, `description_changeset`,
`enabled_changeset`) with `optimistic_lock(:lock_version)`.

## Risks / Trade-offs

- [The `signaling-server-api` delta modifies a requirement that exists
  only in the unarchived change
  `add-signaling-server-api-keys-to-signaling-server-admin-portal`] →
  archive/sync that change before this one; ordering is noted in the
  proposal and tasks.
- [A second credential table behind one plug widens the auth surface]
  → dispatch stays prefix-explicit (unknown `env_prefix` still 401s);
  failure paths remain indistinguishable.
- [Duplicated page/schema code across two portals grows the
  copy-paste footprint] → accepted; the portals are deliberately
  isolated so each can evolve independently (portal spec's stated
  purpose).

## Migration Plan

Standard portal-repo Ecto migration; applying it creates an empty
`application_api_keys` table — no data backfill, no existing rows
affected. Rollback is `mix ecto.rollback` on the portal repo, dropping
the table. Deploy order relative to the signaling-server API keys
change is irrelevant at the database level; only the spec-sync ordering
above matters.
