# Proposal

## Why

The admin portal can register remote signaling service applications, but
it cannot store the `saak_` API key secrets those services issue — so
there is no credential for the main app to call a signaling service's
application API with (e.g. `shared-link-connection-credentials`). This
completes the credential half of the signaling-service registry,
mirroring what stream service apps already have; it was explicitly
deferred by `signaling-service-apps`.

## What Changes

- New `signaling_service_app_api_keys` table and
  `SignalingServices.SignalingServiceAppApiKey` schema — `name`, pasted
  `saak_` secret stored as AES-256-GCM ciphertext, `enabled` (default
  true), `lock_version`, `deleted_at`; soft-deleted (secret nulled),
  secret immutable after create, at most one enabled key per app.
- `SignalingServices` context gains key management
  (list/get/create/rename/enable/disable/change/delete/decrypt) and
  credential resolution: `has_enabled_api_key?/1` and
  `self_credential(channel_name)` returning `{:ok, host, secret}` for
  the enabled `self` app on a channel.
- New `SignalingServices.ApiKeysLive` page at
  `/admin/signaling-service/apps/api-keys` with the required app filter
  dropdown, add/rename/enable-toggle/remove modals — same UX as the
  stream service API keys page.
- Sidebar gains an "API Keys" sub-item under "Signaling Service".
- No `RestAPI` client and no remote calls — the keys are stored and
  resolved only; consuming endpoints and signing keys are a later
  change.

## Capabilities

### New Capabilities

### Modified Capabilities

- `signaling-service`: adds API key record, encrypted-secret storage,
  one-enabled-per-app, soft-delete, optimistic-concurrency, portal
  management page, and per-channel credential resolution requirements.
- `admin-portal`: the "Signaling Service" sidebar item gains an "API
  Keys" sub-item in the Admin navigation requirement.

## Impact

- `lib/video_conference/admin_portal/signaling_services/` — new
  `signaling_service_app_api_key.ex`, `key_encryption.ex` (reads
  `:signaling_server_keys[:encryption_secret]`); `signaling_service_app.ex`
  gains `has_many :api_keys`.
- `lib/video_conference/admin_portal/signaling_services.ex` — key
  management + credential resolution functions.
- `lib/video_conference_web/admin_portal/live/signaling_services/api_keys_live.ex` — new LiveView.
- `lib/video_conference_web/admin_portal/router.ex` — new route plus its
  `/admin`-prefixed mirror route.
- `lib/video_conference_web/admin_portal/admin_components.ex` — sidebar
  sub-item.
- `priv/repo/migrations/` — new `signaling_service_app_api_keys` table
  with a `:string` foreign key to `signaling_service_apps.id` and a
  partial unique index on `(signaling_service_app_id) WHERE enabled AND
  deleted_at IS NULL`.
- Tests/fixtures: `signaling_services_fixtures.ex`,
  `signaling_services_test.exs`, new
  `signaling_services_api_keys_live_test.exs`.
