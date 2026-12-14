# Proposal

## Why

Remote signaling servers need their own credentials to authenticate with
the signaling server admin portal, the same way remote stream servers
authenticate with the stream server admin portal. The portal has no
credential a physical signaling server can present and no API-key
authentication machinery — the keys, the management page, and the auth
plug must exist before any remote-facing endpoint can be added.

## What Changes

- New `signaling_server_api_keys` table and `SignalingServers.ApiKey`
  schema: UUID primary key, required `signaling_server_id` reference,
  non-unique required `name`, unique `prefix` (the secret's lookup
  prefix), optional `description`, `enabled` flag, bcrypt-hashed
  secret, `lock_version` for optimistic concurrency, timestamps. Names
  are NOT unique within a server; only the hashed secret is unique per
  server.
- New `SignalingServerAdminPortal.ApiKeySecret` module that owns secret
  generation (`env_prefix <> "_" <> prefix_id <> "_" <> <random>`) and
  hashing, mirroring `StreamServerAdminPortal.ApiKeySecret`, so a future
  application-key scope can share it.
- `SignalingServers` context gains API key functions: list a server's
  keys, get one (by id and by `prefix`), create (returns the plaintext
  secret once), rename, edit description, enable, disable, and a
  changeset builder. Updates are guarded by `lock_version`. There is no
  delete and no event-store emission, mirroring the stream server API
  keys.
- New `SignalingServerApiKeysLive` page at
  `/signaling-server-admin/signaling-servers/api-keys` (plus the
  `/signaling-server-admin`-prefixed mirror route), index-only:
  - a required, searchable signaling server filter whose options read
    "name (host)" — no "all servers" option; until a server is picked
    the page prompts to select one and offers no add action; the choice
    is reflected in the `?signaling_server_id=` URL param.
  - an "Add API key" button opening a modal with name, description, and
    enabled fields; the owning server is shown read-only as
    "name (host)" taken from the current filter.
  - a one-time secret banner after creation (copy + dismiss).
  - a per-field-edited table showing each key's `prefix` in an API KEY
    column with a copy button: a rename modal, a description modal, and
    an enabled checkbox toggling immediately.
- The portal sidebar's "Signaling servers" item gains an "API keys"
  sub-item, mirroring the stream server portal sidebar.
- New `:api` pipeline and an `ApiKeyAuth` plug in the signaling server
  admin portal router: reads the `X-API-Key` header, parses the
  `env_prefix <> "_" <> prefix_id <> "_" <> random` secret structure,
  looks the credential up by its stored `prefix` under the `"sigak"`
  scope, verifies the secret with bcrypt, and requires it to be enabled.
  On success it assigns `{:signaling_server, key}` as
  `conn.assigns.api_credential`; every failure halts with the same 401
  JSON body. No API endpoints are routed yet — the plug and pipeline arm
  the portal so the first endpoint change only adds routes.

## Capabilities

### New Capabilities

- `signaling-server-api-keys`: per-signaling-server API key credentials
  in the signaling server admin portal — hashed-secret records,
  `sigak_` secret generation, one-time secret display, the
  server-filtered admin page, and per-field management.
- `signaling-server-api`: API-key authentication for the portal's
  remote-facing REST API — the `X-API-Key` contract, `sigak` credential
  resolution, and indistinguishable 401 failures. Endpoint requirements
  land with the first endpoint change.

### Modified Capabilities

- `signaling-server-admin-portal`: the "Portal navigation" requirement
  gains an "API keys" sub-item under the "Signaling servers" sidebar
  item.

## Impact

- **Code**: `lib/video_conference/signaling_server_admin_portal/` (new
  `api_key_secret.ex`, `signaling_servers/api_key.ex`, extended
  `signaling_servers.ex`),
  `lib/video_conference_web/signaling_server_admin_portal/` (new
  `api_key_auth.ex`, `live/signaling_server_api_keys_live.ex`,
  `router.ex`, `admin_components.ex`)
- **Database**: new migration in
  `priv/signaling_server_admin_portal_repo/migrations`
- **Behavior**: no routed API endpoints and no application API keys are
  added; the portal gains authentication machinery only. No events, no
  API key deletion.
