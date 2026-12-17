# Proposal

## Why

The stream server admin portal has no signing-key registry. Its
signaling counterpart already manages portal-global JWT signing key
pairs at `/signaling-server-admin/signing-keys` — the private halves a
portal uses to mint tokens, kept as the source of truth before any
endpoint consumes them. The stream side needs the same registry so its
portal can hold key material ahead of whatever signer consumer comes
next, keeping the two server admin portals symmetric.

## What Changes

- Add `VideoConference.StreamServerAdminPortal.SigningKeys` — a
  portal-global signing-key registry mirroring
  `SignalingServerAdminPortal.SigningKeys`: list/get/create (pasted
  pair, validated), generate (server-side key pair), rename,
  enable/disable, and soft-delete that wipes `private_key` in the same
  write. A key's record id serves as its `kid`. Mutations emit no
  event-store events — the registry is plain record state.
- Add `StreamServerAdminPortal.SigningKeys.SigningKey` — the schema
  with the same supported-algorithm set (RS256/384/512,
  ES256/384/512, EdDSA; default RS256), pasted-pair validation,
  optimistic locking via `lock_version`, and soft delete.
- Add `StreamServerAdminPortal.KeyEncryption` — AES-256-GCM
  encrypt/decrypt for stored `private_key`, reading the pre-wired
  `:stream_server_keys, :encryption_secret` config (same
  `SECRET_KEY_TO_ENCRYPT_PRIVATE_KEY` env var the signaling portal
  uses).
- Add a `signing_keys` table migration in
  `priv/stream_server_admin_portal_repo/migrations`.
- Add `SigningKeysLive` at `/stream-server-admin/signing-keys` (plus
  the `/signing-keys` route and `/stream-server-admin`-prefixed mirror
  route), mirroring the signaling page: list with masked public key
  expandable to PEM, enabled toggle, add via paste or generate with
  algorithm selector, rename and remove actions.
- Add a "Signing keys" sidebar link, mirroring its position in the
  signaling sidebar.
- Explicitly out of scope: no `AuthToken`, no API endpoint, no signer
  consumer — registry only.

## Capabilities

### New Capabilities

- `stream-server-signing-keys`: Portal-global JWT signing key pairs in
  the stream server admin portal — persistence, secrecy, pasted-pair
  validation, server-side generation, management, and the
  `/stream-server-admin/signing-keys` page. Mirrors the existing
  `signaling-server-signing-keys` capability.

### Modified Capabilities

- `stream-server-admin-portal`: Portal navigation gains a "Signing
  keys" item.

## Impact

- **New code**:
  `lib/video_conference/stream_server_admin_portal/signing_keys.ex`,
  `signing_keys/signing_key.ex`, `key_encryption.ex`,
  `lib/video_conference_web/stream_server_admin_portal/live/signing_keys_live.ex`,
  one migration in `priv/stream_server_admin_portal_repo/migrations`.
- **Changed code**:
  `lib/video_conference_web/stream_server_admin_portal/router.ex`
  (new live routes + mirror route),
  `lib/video_conference_web/stream_server_admin_portal/admin_components.ex`
  (sidebar link).
- **Config**: none — `:stream_server_keys, :encryption_secret` is
  already defined in `config/runtime.exs` and `config/test.exs`, fed
  by `SECRET_KEY_TO_ENCRYPT_PRIVATE_KEY`.
- **Tests**: mirrored context, schema, key-encryption, and LiveView
  tests under `test/`.
- **Unchanged**: `StreamServerPublicKey` and its `ssak_`/`aak_` APIs,
  the application-signed stream join token flow, every external
  contract.
