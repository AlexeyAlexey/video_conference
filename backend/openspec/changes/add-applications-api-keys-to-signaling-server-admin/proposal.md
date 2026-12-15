# Proposal

## Why

Customers integrating with the signaling server need their own API
credentials to call the portal's application-facing API — the endpoint
that hands out signaling-server connection credentials is a separate
follow-up change. The signaling server admin portal already manages
applications, but has no per-application credential: no key record, no
management page, and the `X-API-Key` plug recognizes only `sigak_`
signaling-server keys.

## What Changes

- New `application_api_keys` table in the signaling portal database and
  `SignalingServerAdminPortal.Applications.ApiKey` schema: UUID primary
  key, required non-unique `name`, unique `prefix` holding the secret's
  `"saak_" <> prefix_id` lookup prefix, a secret stored only as a bcrypt
  hash, a required `application_id` association, an `enabled` flag, a
  `lock_version`, and timestamps. The hashed secret is unique within one
  application.
- `Applications` context gains API key functions: list an application's
  keys, get one by id and by `prefix`, create (returns the plaintext
  secret once), rename, edit description, enable, disable, and a
  changeset builder. Updates are `lock_version`-guarded. There is no
  delete action and no event-store emission, matching both existing
  API key precedents (stream portal `aak_` keys, signaling `sigak_`
  keys). `list_applications/1` gains a `:search` option for the page's
  searchable filter.
- The shared `SignalingServerAdminPortal.ApiKeySecret` module also
  serves the `"saak"` ("signaling application api key") scope —
  generation and hashing stay in one place.
- New `ApiKeysLive` page at
  `/signaling-server-admin/applications/api-keys` (plus the
  `/signaling-server-admin`-prefixed mirror route): a required,
  searchable application filter whose options read "name (channel
  label)" — names are not unique, so the channel label disambiguates.
  Until an application is picked the page prompts to select one, lists
  no keys, and offers no add action; the choice is reflected in the
  `?application_id=` URL param. An "Add API key" modal shows the
  application read-only and accepts name, description, and enabled;
  rename, description edit, and enabled toggle are per-field controls;
  the generated secret displays exactly once.
- Portal sidebar: an "API keys" sub-item under "Applications".
- `ApiKeyAuth` recognizes `"saak"` secrets: looked up by prefix, hash-
  verified, required enabled, assigned as `{:application, key}` in
  `conn.assigns.api_credential` — issued keys authenticate immediately,
  so a future endpoint needs no auth changes.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `signaling-server-applications`: gains requirements for the
  application API key record, its secret generation and hashed storage,
  the API keys management page with its required application filter,
  per-field key management, and optimistic concurrency for keys; the
  description-truncation and responsive-UI requirements widen to cover
  the API keys page.
- `signaling-server-admin-portal`: the "Portal navigation" requirement
  gains an "API keys" sub-item under "Applications" and a scenario for
  navigating to the page.
- `signaling-server-api`: the "API key authentication via X-API-Key"
  requirement gains `"saak"` as a recognized `env_prefix` dispatching to
  application API keys, with the credential assigned as
  `{:application, key}`.

## Impact

- New portal-database migration `create_application_api_keys` in
  `priv/signaling_server_admin_portal_repo/migrations/`.
- New `lib/video_conference/signaling_server_admin_portal/applications/api_key.ex`;
  `lib/video_conference/signaling_server_admin_portal/applications.ex`
  extended with key functions and a `:search` option.
- New `lib/video_conference_web/signaling_server_admin_portal/live/api_keys_live.ex`;
  `admin_components.ex` (sidebar sub-item), `router.ex` (live route +
  mirror route), `api_key_auth.ex` (`"saak"` branch).
- Ordering: the `signaling-server-api` delta modifies a requirement
  introduced by `add-signaling-server-api-keys-to-signaling-server-admin-portal`;
  that change must be archived/synced before this one.
- Out of scope: the endpoint that consumes the credential (issuing
  signaling-server connection credentials), default application/key
  seeding, domain events for key mutations, and key deletion.
