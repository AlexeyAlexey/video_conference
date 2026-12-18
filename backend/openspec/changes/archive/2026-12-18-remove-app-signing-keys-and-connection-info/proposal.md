# Proposal

## Why

Applications no longer sign their own stream-server join JWTs — tokens are minted by the portal's own signing keys through the `connection-credentials` endpoint, which superseded `connection-info`. The machinery that supported app-side signing is now dead weight: the `connection-info` endpoint, the app signing-key registry in `/admin` (including its remote publish/sync API calls), and the per-application stream server public keys (page, context, API endpoints, and domain events) in the stream server admin portal.

## What Changes

- **BREAKING** Remove `POST /stream-server-admin/api/application/connection-info`: the `ConnectionInfoController#show` action, the `Applications.ConnectionInfo` context module, its request validation, and the response/error rendering specific to it. `GET /available-countries` (same controller) and `POST /connection-credentials` are unaffected.
- **BREAKING** Remove the `/admin/stream-service/apps/signing-keys` page and backend: the `StreamServiceSigningKey` schema, the signing-keys section of `AdminPortal.StreamService` (including `self_signing_parameters` and `publish_signing_key`), and the signing-keys sidebar link. Remove `mix init.admin.signing_key` and the signing-key generation step of `mix init.admin.stream_service` and `init.sh`. Drop the `stream_service_signing_keys` table.
- **BREAKING** Remove the `/admin` → remote API calls that served signing-key publish/sync: all `StreamService.RestAPI` functions except `connection_credentials` (`connection_info`, `available_countries`, `add/get/enable/disable/remove_public_key` — all already dead code).
- **BREAKING** Remove the `/stream-server-admin/applications/stream-server-public-keys` page and the `/stream-server-admin/api/application/public-keys/*` endpoints: `StreamServerPublicKeysLive`, `PublicKeysController` + JSON modules, the `StreamServerPublicKey` schema, the stream server public keys section of `Applications` (keeping the shared `authenticated_application`), and the four `StreamServerPublicKeyWas*` event modules. Drop the `stream_server_public_keys` table.
- Update portal sidebar navigation, test fixtures (`self_app_fixture` drops key generation; event-listener tests repoint to a surviving event), the init task help text, and README registration docs.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `application-connection-info`: all requirements removed — the endpoint is deleted.
- `application-stream-server-keys`: all requirements removed — the public-keys API is deleted.
- `portal-public-stream-server-keys`: all requirements removed — the portal page, record, and events are deleted.
- `stream-service`: the twelve signing-key requirements are removed; shared requirements (optimistic concurrency, key deletion, key soft delete, remote API client scope, responsive UI) are updated to drop signing-key and public-keys references.
- `stream-server-admin-portal`: portal navigation updated to drop the "Stream server public keys" sidebar item.

## Impact

- **Code**: ~3,500+ lines removed across `lib/` and `test/` — controllers/LiveViews (`connection_info_*` partial, `public_keys_*`, `stream_server_public_keys_live`, `stream_service_signing_keys_live`), context sections (`Applications`, `AdminPortal.StreamService`), schemas (`StreamServerPublicKey`, `StreamServiceSigningKey`), four event modules, `StreamService.RestAPI`, router entries, sidebar links, fixtures.
- **APIs removed**: `POST /stream-server-admin/api/application/connection-info` and `GET|POST /stream-server-admin/api/application/public-keys/*`. Unchanged: `GET .../available-countries`, `POST .../connection-credentials`, `GET /stream-server-admin/api/stream-server/public-key`.
- **Databases**: new migrations drop `stream_service_signing_keys` (main repo) and `stream_server_public_keys` (stream server admin portal repo). Historical `events`/`streams` rows referencing the deleted event module names remain as append-only history.
- **Tooling/docs**: `mix init.admin.signing_key` deleted; `mix init.admin.stream_service`, `init.sh`, and the `init.stream_server_admin.stream_server` next-step hint updated; README endpoint table and registration walkthrough updated.
