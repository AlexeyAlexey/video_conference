# Proposal

## Why

Signaling join JWTs are minted today from a single static
`SIGNALING_SERVER_PRIVATE_KEY` env var. There is no managed key
material in the signaling server admin portal — no way to add a second
key, rotate, or disable a compromised one without redeploying both
services. The portal needs a registry of JWT signing key pairs,
global to the portal (not tied to any signaling server or
application), before any endpoint can mint or serve keys from it.

## What Changes

- New `signing_keys` table in the signaling server admin portal
  database: binary id primary key (the record id doubles as the JWT
  `kid`), required `name`, `algorithm` (default `RS256`), `public_key`,
  encrypted `private_key`, `enabled` flag, `lock_version`,
  `deleted_at`, timestamps. No foreign keys — the keys are global to
  the portal.
- New `SignalingServerAdminPortal.SigningKeys.SigningKey` schema with
  create, rename, enabled-toggle, and soft-delete changesets.
  Soft-delete nulls `private_key` in the same write; every update is
  guarded by `lock_version`. No event-store emission, mirroring the
  API keys convention.
- New `SignalingServerAdminPortal.KeyEncryption` module — the same
  `Plug.Crypto.MessageEncryptor` AES-256-GCM construction as
  `AdminPortal.StreamService.KeyEncryption`, but reading a portal-local
  config slot (`:signaling_server_keys`, `encryption_secret`) fed by
  the existing `SECRET_KEY_TO_ENCRYPT_PRIVATE_KEY` env var.
- New `SignalingServerAdminPortal.SigningKeys` context: list non-deleted
  keys ordered by name, get one, create (pasted pair), generate a pair
  server-side via JOSE (returns `{:ok, key, public_pem}`), rename,
  enable, disable, soft-delete.
- Pasted keys are validated before insert: the private PEM must parse,
  its key type must fit the selected algorithm, and its derived public
  half must equal the pasted `public_key`.
- New `SigningKeysLive` page at
  `/signaling-server-admin/signing-keys` (plus the
  `/signaling-server-admin`-prefixed mirror route), mirroring
  `StreamServiceSigningKeysLive` minus the app filter, publish action,
  and key-id edit: an "Add signing key" modal with paste/generate
  modes and an algorithm dropdown; a table showing name (rename), key
  id (the record id), algorithm, masked public key (reveal modal),
  enabled checkbox, and a row-actions menu with Remove.
- A top-level "Signing keys" item in the portal sidebar, between
  "Signaling servers" and "Applications".

Out of scope: any JWT-minting endpoint, any `sigak_`-authenticated
public-keys endpoint for signaling servers, and switching
`Signaling.AuthToken` off the env key — those are separate changes.

## Capabilities

### New Capabilities

- `signaling-server-signing-keys`: portal-global JWT signing key pairs
  in the signaling server admin portal — encrypted private halves,
  paste/generate registration with key-pair validation, and per-key
  rename/enable/remove management in the admin page.

### Modified Capabilities

- `signaling-server-admin-portal`: the "Portal navigation" requirement
  gains a top-level "Signing keys" sidebar item between "Signaling
  servers" and "Applications".

## Impact

- **Code**: `lib/video_conference/signaling_server_admin_portal/` (new
  `key_encryption.ex`, `signing_keys.ex`,
  `signing_keys/signing_key.ex`),
  `lib/video_conference_web/signaling_server_admin_portal/` (new
  `live/signing_keys_live.ex`, edited `admin_components.ex`,
  `router.ex`).
- **Database**: new migration in
  `priv/signaling_server_admin_portal_repo/migrations` creating
  `signing_keys`.
- **Config**: new `:signaling_server_keys` config slot in
  `config/runtime.exs` and `config/test.exs`, fed by the existing
  `SECRET_KEY_TO_ENCRYPT_PRIVATE_KEY` env var — no new env vars.
- **Tests**: fixtures in
  `test/support/fixtures/signaling_server_admin_portal_fixtures.exs`,
  context tests, LiveView tests.
