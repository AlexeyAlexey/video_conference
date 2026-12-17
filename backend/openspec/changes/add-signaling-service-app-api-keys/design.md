# Design

## Context

`AdminPortal.SignalingServices` currently manages only apps
(`SignalingServiceApp` — string `id`, `channel_name`, per-channel
`self`, `enabled`). The stream-service counterpart
(`AdminPortal.StreamService` + `StreamServiceApiKeysLive`) is the
established pattern this change mirrors; the remote signaling server
admin portal mints `saak_` application secrets that admins paste in.

## Goals / Non-Goals

**Goals:**

- Persist `saak_` secrets per signaling service app, encrypted at rest,
  manageable from the portal.
- Resolve the per-channel self credential for future remote calls.
- Keep the UI and semantics identical to the stream service API keys
  feature wherever the data model allows.

**Non-Goals:**

- No `RestAPI` client, no remote calls, no consumers of
  `self_credential/1` yet — the next change (signing keys + remote
  endpoints) adds them.
- No signing keys for signaling services.
- No validation of the pasted secret's `saak_` prefix (stream validates
  none either).

## Decisions

- **Separate `SignalingServiceAppApiKey` schema and
  `signaling_service_app_api_keys` table**, mirroring
  `StreamServiceAppApiKey` field-for-field — except the foreign key,
  which is `:string` because `signaling_service_apps.id` is an
  admin-entered string, not a `:binary_id`. `belongs_to
  :signaling_service_app, SignalingServiceApp, type: :string`. *Why not
  share one table:* the two app tables have different key types and the
  codebase already keeps parallel per-service registries.
- **One enabled key per app** via a partial unique index
  `(signaling_service_app_id) WHERE enabled AND deleted_at IS NULL` —
  the same shape as `:stream_service_app_api_keys_one_enabled_index`.
  The changeset maps the SQLite-reported constraint
  (`signaling_service_app_api_keys_signaling_service_app_id_index`)
  back to the `enabled` error, same workaround as the stream schema.
- **New `SignalingServices.KeyEncryption`** reading
  `:signaling_server_keys[:encryption_secret]` — a third copy of the
  AES-256-GCM `Plug.Crypto.MessageEncryptor` module, following the
  existing one-module-per-context precedent
  (`StreamService.KeyEncryption`,
  `SignalingServerAdminPortal.KeyEncryption`). *Alternative considered:*
  reuse `StreamService.KeyEncryption`; rejected — it reads the wrong
  config key and crosses a context boundary for a 44-line module. The
  env secret is the same, so ciphertexts are compatible either way.
- **`self_credential(channel_name)` is channel-scoped**, unlike
  stream's zero-argument version, because `self` is unique per
  `channel_name` on signaling apps. Single query driven by the app:
  `self AND enabled AND channel_name`, left-joining the enabled
  non-deleted key. Returns `{:ok, host, secret}` |
  `{:error, :no_self_app}` | `{:error, :no_enabled_api_key}` — a
  disabled self app yields `:no_self_app`, matching stream semantics.
- **`has_enabled_api_key?(app_id)`** mirrors stream: enabled app AND
  enabled non-deleted key.
- **LiveView mirrors `StreamServiceApiKeysLive`** under
  `SignalingServices.ApiKeysLive` — `?app_id=` filter via
  `DropdownComponent`, add/rename/delete modals, enabled checkbox,
  masked secret (first 12 chars + ellipsis). Route
  `/signaling-service/apps/api-keys` **plus** the
  `/admin/signaling-service/apps/api-keys` mirror route — required by
  the `forward "/admin"` + LiveView `route_info` quirk documented in
  the admin router.
- **App schema gains `has_many :api_keys`** so the self-credential
  query can `assoc(a, :api_keys)` exactly like the stream version.

## Risks / Trade-offs

- [String foreign keys give up the UUID cast the stream table had] →
  the FK is `null: false` + `references`, so orphan keys are impossible;
  the assoc_constraint keeps the changeset error instead of a crash.
- [`self_credential/1` has no caller yet] → it's a pure query; it lands
  with the data it reads and unblocks the next change without schema
  churn.
- [Deleted-at index naming differs from stream] → keep SQLite's
  reported index name (`..._signaling_service_app_id_index`) in the
  `unique_constraint` name — documented in the stream schema's comment.
