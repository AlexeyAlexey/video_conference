# Design

## Context

`SignalingServerAdminPortal` already has a portal-global signing-key
registry: `signing_keys.ex` (context), `signing_keys/signing_key.ex`
(schema + pasted-pair validation), `key_encryption.ex` (AES-256-GCM via
`Plug.Crypto.MessageEncryptor`), a `signing_keys` table, a
`SigningKeysLive` page at `/signaling-server-admin/signing-keys`, and a
sidebar link. `StreamServerAdminPortal` has none of these — it is the
only feature the two portals do not share. The
`:stream_server_keys, :encryption_secret` config is already wired in
`config/runtime.exs` and `config/test.exs`, fed by the same
`SECRET_KEY_TO_ENCRYPT_PRIVATE_KEY` env var the signaling portal reads.

## Goals / Non-Goals

**Goals:**

- Feature-parity registry in `StreamServerAdminPortal`: same fields,
  same algorithm set, same validation rules, same secrecy and
  soft-delete semantics, same page behavior.
- Zero divergence from the source behavior — every observable rule in
  `specs/stream-server-signing-keys/spec.md` is the signaling rule
  restated for the stream portal.

**Non-Goals:**

- No `AuthToken` (Joken signer), no API endpoints, no signer consumer.
  The registry is captured ahead of its consumer, as the signaling
  spec frames it ("the source of truth for key material before any
  endpoint mints or serves it").
- No changes to `StreamServerPublicKey` or its `ssak_`/`aak_` APIs —
  that is a different key model (per-application public halves).
- No extraction of shared code between the portals.

## Decisions

- **Copy-adapt, don't share.** The mirrored modules live under
  `StreamServerAdminPortal` and keep their own copies of the
  algorithm map and validation logic. The portals deliberately do not
  import each other (precedent: `StreamServerPublicKey` mirrors
  `StreamServiceSigningKey`'s algorithm set rather than referencing
  it). A shared abstraction would couple two deployments that are
  modeled as separate services.
- **Distinct config key, same env secret.** `KeyEncryption` reads
  `Application.get_env(:video_conference, :stream_server_keys)` —
  already configured — instead of `:signaling_server_keys`. Both
  resolve to `SECRET_KEY_TO_ENCRYPT_PRIVATE_KEY`, honoring the user's
  choice to reuse the env var while keeping each portal's config
  identity.
- **Full context surface, including `first_enabled_signing_key`,
  `decrypt_signing_key`, and `generate_key_pair`.** The first two have
  no caller yet, but they are registry plumbing (fetch/decrypt), cheap
  to mirror, and needed by the eventual signer consumer — omitting
  them would make the "mirror" incomplete.
- **No event-store events**, matching the source: signing-key
  mutations are plain record state, unlike `StreamServerPublicKey`
  mutations which do append domain events.
- **Both route shapes.** `live "/signing-keys"` for the stripped
  dispatch path plus `live "/stream-server-admin/signing-keys"` —
  the prefixed mirror route the forward-mounted router needs for
  LiveView `route_info` resolution, same as every existing route.
- **Sidebar placement mirrors the source**: a top-level "Signing keys"
  link between the "Stream servers" group and the "Applications"
  group.

## Risks / Trade-offs

- Mirrored code can drift → Mitigate by copying the source modules
  verbatim and changing only namespaces/copy, so future diffs stay
  reviewable; tests mirror the source tests too.
- `first_enabled_signing_key`/`decrypt_signing_key` ship unused →
  Accepted: they are part of the registry contract and keep the two
  contexts structurally identical for when a consumer lands.

## Migration Plan

Add the `signing_keys` table via a new migration in
`priv/stream_server_admin_portal_repo/migrations`, run with the portal
repo's normal migration task. Rollback is the standard migration
rollback; no data migration exists.
