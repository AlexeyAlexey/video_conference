# Proposal

## Why

The admin portal needs to hold the private halves of the signing key pairs
whose public halves are registered in the stream server admin portal
(`stream_server_public_keys`). Those private keys sign the JWTs that stream
service apps present to the stream server, so they must be persisted
encrypted, never displayed, and owned by the app that uses them.

## What Changes

- Add `stream_service_signing_keys` records: UUID primary key, optional
  `key_id` (the UUID of the matching public-key record in the stream server
  admin portal — later sent as the JWT `kid`), `name`, `public_key`,
  `private_key` stored only as AES-256-GCM ciphertext via
  `KeyEncryption` and never displayed, `algorithm` (the JWT signing
  algorithm, default `RS256`), `enabled`, a required
  `stream_service_app_id` (each key belongs to exactly one app),
  `lock_version`, and soft delete (`deleted_at`) that wipes
  `private_key` in the same write.
- Admins can **add** a pasted key pair or **generate** one server-side for
  a chosen algorithm (default RS256); the generated public key is shown
  once so it can be copied into the stream server admin portal.
- The public key is revealed by clicking its masked cell; the private key
  is never shown anywhere.
- Per-field editing (no whole-row form): rename, edit `key_id`, toggle
  `enabled`, and delete after confirmation. There is no
  assign/unassign — a key is added to an app and removed from it, never
  moved. A key can only be enabled once `key_id` is set, since a JWT
  `kid` is needed for verification.
- One new admin page `/admin/stream-service/apps/signing-keys`, a
  subitem of Apps in the Stream Service sidebar group, with the same
  required searchable app dropdown as the API keys page — no key list or
  add button until an app is selected, chosen app reflected in the URL.
- JWT signing itself is **not** in scope: this change only manages the
  key material.

## Capabilities

### New Capabilities

### Modified Capabilities

- `stream-service`: add signing key pair records (encrypted private key,
  algorithm, optional `key_id`, required app ownership), their per-app
  management page, and the deletion-wipes-private-key / optimistic
  concurrency rules extended to the new records.

## Impact

- **Code**: `VideoConference.AdminPortal.StreamService` context (new
  schema module + functions), `VideoConferenceWeb.AdminPortal` (new
  LiveView, sidebar link, routes + `/admin`-prefixed mirror routes).
- **Database**: new `stream_service_signing_keys` table in the main
  SQLite database.
- **Dependencies**: none new — `KeyEncryption` (AES-256-GCM) and
  `jose`/`joken` (key generation) are already available.
- **Out of scope**: JWT signing/verification, event store events (the
  event store lives in StreamServerAdminPortal, not this portal).
