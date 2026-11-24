# Proposal

## Why

Portal stream server public keys lack two things the stream server
needs: the signing `algorithm` the key material belongs to (a remote
stream server cannot tell which JWT `alg` a returned public key
enforces), and an idempotency handle for API-driven key creation
(`external_id`). Keys are also hard-deleted and movable between
applications — moves complicate downstream event consumption and are
not a real workflow, and hard deletes destroy history the event store
already tracks.

## What Changes

- Add a required `algorithm` column (default `RS256`, inclusion-validated
  against the supported set `RS256/RS384/RS512/ES256/ES384/ES512/EdDSA` —
  the same set `StreamServiceSigningKey` uses). Chosen in the add modal
  via the shared `DropdownComponent`, shown as a list column, immutable
  after creation.
- Add a nullable `external_id` (UUID) column, set only when a key is
  created through the API. Creating a key whose `external_id` matches a
  live key of the same application returns the existing key (its record
  id is the `key_id`) instead of inserting a duplicate or emitting a
  second event. Updates always address a key by its record id. Unique
  partial index on `(application_id, external_id)` where
  `external_id IS NOT NULL AND deleted_at IS NULL`. The REST endpoint
  itself is out of scope; only the schema/context support lands.
- Add soft delete: a `deleted_at` column; removal sets it instead of
  deleting the row. List and get operations exclude deleted keys.
- Remove "Change app" — a key belongs to one application for its whole
  life: drop the menu item, the change-app modal, the
  `application_changeset`, and
  `move_stream_server_public_key_to_application/2`. **BREAKING**
  (context API).
- Remove the `StreamServerPublicKeyWasMoved` event module and its spec
  coverage. **BREAKING**: already-stored `WasMoved` payloads become
  undecodable dead rows (dev data only).
- `StreamServerPublicKeyWasAdded` gains `algorithm` and `external_id`
  fields so event consumers learn the algorithm without a follow-up
  read.
- The `GET /stream-server-admin/api/stream-server/public-key` response
  gains `algorithm` so the stream server knows which `alg` to enforce.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `portal-public-stream-server-keys`: the record requirement gains
  `algorithm`, `external_id`, and `deleted_at` with immutable
  `application_id`; the management requirement drops "Change app" and
  makes removal a soft delete; the `WasAdded` event carries the new
  fields; the lifecycle-events requirement drops `WasMoved`; new
  requirements cover soft-delete visibility and idempotent creation by
  `external_id`.
- `stream-server-api`: the public-key resolution response gains the
  `algorithm` field.

## Impact

- New migration in `priv/stream_server_admin_portal_repo/migrations/`:
  adds `algorithm` (default `RS256`, `null: false`), `external_id`
  (`binary_id`, nullable), `deleted_at` (`utc_datetime_usec`,
  nullable), and the partial unique index on
  `(application_id, external_id)`.
- `lib/video_conference/stream_server_admin_portal/applications/stream_server_public_key.ex`
  — new fields, `delete_changeset`, `external_id` cast +
  `unique_constraint` on insert, `application_changeset` removed.
- `lib/video_conference/stream_server_admin_portal/applications.ex` —
  `create_stream_server_public_key/1` becomes idempotent on
  `external_id`; `remove_stream_server_public_key/1` soft-deletes;
  list/get queries exclude deleted rows; `move_...` function removed.
- `lib/video_conference/stream_server_admin_portal/applications/events/`
  — `stream_server_public_key_was_added.ex` gains `algorithm` +
  `external_id`; `stream_server_public_key_was_moved.ex` deleted.
- `lib/video_conference_web/stream_server_admin_portal/live/stream_server_public_keys_live.ex`
  — "Change app" menu item/modal/handlers removed; algorithm dropdown
  added to the add modal; algorithm column added to the table.
- `lib/video_conference_web/stream_server_admin_portal/controllers/public_key_controller.ex`
  — response gains `algorithm`.
- Tests in `applications_test.exs`, the LiveView test, and the public
  key controller test updated for soft delete, idempotent create, the
  removed move path, and the new response field.
