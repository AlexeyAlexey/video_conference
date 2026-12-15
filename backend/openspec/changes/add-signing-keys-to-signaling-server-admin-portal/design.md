# Design

## Context

`StreamServiceSigningKey` (main admin portal) is the reference
implementation: encrypted private halves, paste/generate registration,
soft delete, `lock_version`. But its `key_id` binds each key to a
public-key record on the *remote* stream-server portal, which drags in
publish/remote-check/remote-sync machinery. The signaling portal is the
source of truth for its own keys — nothing remote to bind to — so the
model simplifies. The portal deliberately isolates itself: own Repo,
own migrations dir (`priv/signaling_server_admin_portal_repo/migrations`),
own auth. API keys in this portal set the conventions to mirror: plain
`Repo` writes, `lock_version`, no event-store emission.

## Goals / Non-Goals

**Goals:**

- A `signing_keys` table + `SigningKeys.SigningKey` schema +
  `SigningKeys` context in the signaling portal: paste or generate a
  key pair, rename, enable/disable, soft-delete.
- Portal-local `KeyEncryption` (AES-256-GCM) reading a portal-local
  config slot.
- A `SigningKeysLive` page and a top-level "Signing keys" sidebar item.
- Paste-time validation that the submitted pair is coherent.

**Non-Goals:**

- JWT minting, `kid`-aware verification, or any `sigak_`-authenticated
  endpoint serving keys to signaling servers — consumers land in later
  changes.
- Switching `Signaling.AuthToken` from the env key to DB keys.

## Decisions

### D1: Record `id` is the `kid` — no `key_id` column

The stream-service `key_id` exists only to point at a remote record.
Here the record's own id is a perfectly good JWT `kid`: stable,
unique, already a UUID. Rotation mints a new key with a new id; the
verifier resolves by `kid`. Alternatives — a separate optional
`key_id` mirroring the stream schema (rejected: it re-imports the
"enabled iff key_id set" gate for no benefit, and invites editing a
value that JWTs already reference) and no kid at all (rejected: an
identifiable kid costs nothing now and the future key-serving endpoint
will need one).

### D2: Separate `SigningKeys` context, not under `SignalingServers`

API keys live in `SignalingServers` because they belong to a server.
Signing keys are global — putting them under `SignalingServers` would
imply an ownership that doesn't exist. New files:
`signaling_keys.ex` (context) and `signing_keys/signing_key.ex`
(schema), matching the `applications/` + `signaling_servers/` layout.

### D3: Portal-local `KeyEncryption`, shared env var

`AdminPortal.StreamService.KeyEncryption` is copied to
`SignalingServerAdminPortal.KeyEncryption` — same
`Plug.Crypto.MessageEncryptor` AES-256-GCM construction — but reads
`Application.get_env(:video_conference, :signaling_server_keys)`
instead of `:stream_server_keys`. A portal-local module keeps the
portals decoupled in code; reusing the `SECRET_KEY_TO_ENCRYPT_PRIVATE_KEY`
env var keeps deploy config unchanged (same BEAM, same threat model).
Alternative (new dedicated env var) rejected — deploy burden for no
real isolation gain. Alternative (calling the StreamService module
across portals) rejected — the portals intentionally share nothing.

### D4: Paste validation — parse, type-fit, pair-match

One validation pass in the changeset, only when `private_key` is
submitted: JOSE-parse it, check the key's type fits the selected
algorithm's `{kty, params}` from the algorithms map, derive its public
half, and require equality with the submitted `public_key`. Unparseable
→ error on `private_key`; wrong type → error on `algorithm`;
mismatched public → error on `public_key`. Generate mode is unaffected
(JOSE produces the pair itself). The stream version skips this and can
store a key that can never sign — a silent foot-gun this change avoids.

### D5: Soft delete + `lock_version`, no events

Same as stream-service: `deleted_at` set and `private_key` nulled in
one `delete_changeset` write; all updates go through
`optimistic_lock(:lock_version)` + `stale_error_field: :lock_version`.
No event-store emission — consistent with `create_signaling_server_api_key`
(mutations that aren't aggregate state changes emit nothing).

### D6: Page is the stream page minus remote machinery

`SigningKeysLive` mirrors `StreamServiceSigningKeysLive` minus: the
`DropdownComponent` app filter and `?app_id=` param (global keys — no
ownership dimension), the publish action, the key-id edit modal and all
`remote_error`/`check_remote_key` handling. Keeps: paste/generate
segmented add modal (generate hides both PEM fields), `DropdownComponent`
algorithm picker (`algorithm_picked` handle_info), masked public key →
reveal modal (auto-opens after generate with the fresh public PEM),
rename modal, enabled checkbox, row-actions popover with Remove, delete
confirm modal. The key-id column shows the record's `id`.

### D7: Top-level route and sidebar item

`live "/signing-keys", SigningKeysLive, :index` in the authenticated
`live_session`, plus the `/signaling-server-admin`-prefixed mirror
route (required for LV channel `route_info` resolution through the
`forward`). Sidebar: a top-level `<li>` between "Signaling servers"
and "Applications" — the keys are portal-global, so they don't nest
under the per-server group the way "API keys" does.

## Risks / Trade-offs

- [Keys exist but nothing consumes them yet] → acceptable: this change
  lands the registry and admin UX; minting/serving endpoints are the
  documented next changes and need this registry to exist first.
- [Soft-deleted rows keep name/algorithm/public_key forever] →
  deliberate: preserves an audit trail of retired `kid`s; only the
  secret is wiped.
- [Shared `SECRET_KEY_TO_ENCRYPT_PRIVATE_KEY` across portals] → same
  deployment, same process; a dedicated env var can be introduced later
  without a schema change since only the config slot's source changes.
- [Paste validation couples form errors to JOSE parsing] → scoped to
  the create changeset only; generate path bypasses it.

## Migration Plan

New table in the portal database; run the portal repo migration
(`mix ecto.migrate` covers `SignalingServerAdminPortal.Repo`). Add the
`:signaling_server_keys` config slot wired to the existing env var —
no new env vars required. Rollback: revert the change and drop the
table; no other feature reads it.
