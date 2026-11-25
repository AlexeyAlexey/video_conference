# Proposal

## Why

Signing keys in the admin portal hold the private half of JWT signing key
pairs, but their public halves must live in the remote stream service for
JWT verification to work. Today an admin has to copy a generated public key
into the stream server admin portal by hand and paste the resulting key id
back — a manual, error-prone round trip. The remote application API
(`application-stream-server-keys`) now exposes public-key management
endpoints, so the admin portal can publish and manage public keys itself.

## What Changes

- Each signing key row gets a three-dot actions menu offering **Publish**
  and **Remove**; the existing standalone Remove button moves into the menu.
- **Publish** calls the remote `POST /api/application/public-keys/add` with
  the key's `public_key`, `algorithm`, `enabled` (false — unpublished keys
  are always disabled), `name`, and `external_id` set to the signing key's
  own id, then stores the returned `key_id` on the signing key. A key is
  considered published when its `key_id` is present.
- The Publish item is disabled with a tooltip when it cannot run:
  "Key is already published" when `key_id` is present, "No enabled API key"
  when the app has no enabled `aak_` credential (published state wins if
  both apply).
- Toggling **enabled** on a published key first calls the remote
  `enable`/`disable` endpoint; the local flag is written only on success so
  local state never claims something the remote disagrees with. Unpublished
  keys keep the existing local-only behavior.
- **Remove** on a published key calls remote `remove` first, then the
  existing local soft-delete (which wipes the private key). A remote 404
  counts as already removed and the delete proceeds; any other remote
  failure aborts the delete with an error.
- Manual `key_id` edits follow the same published definition: setting a
  `key_id` from blank fetches the new id's remote record and requires
  its public key (newlines ignored), `enabled` flag, and `algorithm`
  to match the local record — a mismatch is rejected, echoing values
  only for `enabled`/`algorithm` — while any
  change on a published key, clearing or repointing, is rejected; a
  published key's `key_id` is immutable and unpublishing happens only
  by deleting the key.
- The remote application API gains `GET /api/application/public-keys/get`
  returning `%{key_id, key, name, description, algorithm, external_id,
  enabled}` for a live key.
- `StreamService.RestAPI` gains POST support and public-keys client
  functions (`add`, `get`, `enable`, `disable`, `remove`).
- Signing private keys are never decrypted for or included in any
  request — publish transmits only `public_key`; the `aak_` credential
  is the sole decrypted secret and travels only in the `X-API-Key`
  header.

## Capabilities

### New Capabilities

### Modified Capabilities

- `stream-service`: the Remote API client scope requirement grows to cover
  the public-keys endpoints; the Signing key management requirement grows
  publish/remove menu actions and remote-synchronized enable/disable and
  removal.

## Impact

- `lib/video_conference/admin_portal/stream_service/rest_api.ex` — POST
  helpers and public-keys client functions.
- `lib/video_conference/admin_portal/stream_service.ex` — orchestration
  that resolves the app's enabled API key, calls the remote service, and
  only then writes local state.
- `lib/video_conference_web/admin_portal/live/stream_service_signing_keys_live.ex`
  — row actions menu, publish flow, remote-synced toggle/remove, tooltip
  states, and the app's enabled-credential availability.
- Tests: `rest_api_test.exs`, `stream_service_test.exs`, and
  `stream_service_signing_keys_live_test.exs` extended using the existing
  `:stream_service_rest_api` `plug:` stubbing.
