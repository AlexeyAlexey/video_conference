# Design

## Context

The admin portal keeps a local registry of remote stream service apps:
each `StreamServiceApp` carries the remote application's `host` and owns
`StreamServiceAppApiKey` records holding pasted `aak_` secrets (encrypted,
at most one enabled per app). `StreamServiceSigningKey` records hold the
private halves of JWT signing pairs; `key_id` links a signing key to the
matching public-key record on the remote service, and a key cannot be
enabled without one — so an unpublished key is always disabled.

`StreamService.RestAPI` is the existing Req client scope: it builds
requests with `base_url: app.host`, sends the decrypted secret as
`X-API-Key`, maps 2xx to `{:ok, body}` / others to `{:error, status, body}`,
and merges `Application.get_env(:video_conference, :stream_service_rest_api)`
into the Req options so tests can stub the remote with `plug:`.

The remote application API already offers `public-keys` `add` (idempotent
on `external_id`, returns `%{key_id}`), `enable`, `disable`, and `remove`
under `/stream-server-admin/api/application/` — see
`application-stream-server-keys` spec. See proposal.md for motivation.

## Goals / Non-Goals

**Goals:**

- Publish a signing key's public half to the remote service in one click,
  retry-safe, storing the returned `key_id`.
- Keep local `enabled` and removal state consistent with the remote for
  published keys: remote first, local write only on success.
- Extend `RestAPI` with POST support and the four public-keys calls.

**Non-Goals:**

- Propagating renames or other metadata edits to the remote record (the
  remote API has `rename`/`change-description`; not wired up here).
- An "unpublish" action that clears `key_id` without deleting the key —
  the manual key-id edit remains the escape hatch.
- Unpublishing or otherwise touching the remote on behalf of keys managed
  outside this page.

## Decisions

### Orchestration lives in the `StreamService` context

`publish_signing_key/2`-style context functions own the whole flow —
resolve the app's enabled API key, decrypt it, call `RestAPI`, then write
local state. The LiveView only maps results to flash/assigns.

*Alternative:* call `RestAPI` from the LiveView directly. Rejected —
credential selection/decryption and the remote-then-local ordering are
domain rules, not UI concerns, and putting them in the context keeps them
testable without LiveView plumbing.

### Publish transmits only public key material

The publish request reads the key's `public_key` (stored as plaintext
PEM) — the `private_key` ciphertext is never decrypted for or included
in any remote call. No decryption API for signing private keys exists
today and none is added. The only secret ever decrypted is the app's
`aak_` credential, and it travels exclusively in the `X-API-Key` header,
never in a request body.

### `external_id` is the signing key's own id

Publish sends `external_id: signing_key.id`. The remote deduplicates live
keys on `external_id`, so a retry after a lost response returns the same
`key_id` instead of creating a second remote record — publish becomes
idempotent for free. It also leaves a back-pointer from the remote record
to the local row.

### Remote-first mutation ordering

For published keys, enable/disable/remove call the remote endpoint first;
the local write happens only on `{:ok, _}`. Local state therefore never
asserts enabled/removed while the remote disagrees.

- Remote **404** on enable/disable (stale `key_id` — remote key removed
  out of band): surface an error, leave `enabled` and `key_id` untouched.
  The existing edit-key-id control is the recovery path.
- Remote **404** on remove: the desired end state (remote key gone) already
  holds, so the local soft-delete proceeds.
- Any other remote failure on remove: abort the delete and show an error —
  we never hide a local key while the remote may still trust it.

### Manual `key_id` edits are publish/unpublish gestures

Since `key_id` presence *is* the published state, the edit-key-id control
gains semantics rather than staying a raw field edit:

- blank → non-blank: store the id; the key counts as published with no
  remote call — the admin is asserting the remote record already exists
  (registered out of band).
- non-blank → blank or different id: the same confirmation modal ("If
  you remove key id, key will be unpublished.") gates the unpublish
  flow. For a repoint, the new `key_id` is synced first — remote
  `enable`/`disable` matching the local `enabled` flag, which also
  validates the id exists remotely — then the old `key_id` is
  remote-removed, then the submitted value is stored. Clearing skips
  the sync step. A remote 404 on the old key counts as already removed;
  any other remote failure aborts and keeps the old `key_id` (an early
  sync failure leaves the remote fully untouched). Clearing still
  forces `enabled` false via the existing changeset rule, preserving
  the unpublished ⇒ disabled invariant.

### Credential resolution

Publish and published-key mutations use the app's enabled API key (at most
one exists per the enabled uniqueness constraint), decrypted with the
existing `decrypt_api_key/1`. When the app has no enabled key — or the
stored ciphertext fails to decrypt — publish is unavailable; the LiveView
disables the menu item with the "No enabled API key" tooltip, and the
context still returns an error rather than raising if invoked anyway.

### `RestAPI` extension

Add a `post/4` helper beside `get/4` (same `request/2` pipeline, JSON body
params, same response mapping) and thin wrappers:
`add_public_key(host, secret, params)`, `enable_public_key/3`,
`disable_public_key/3`, `remove_public_key/3`. The existing `plug:` stub
mechanism covers them in tests unchanged.

### Row menu and disabled tooltips

Reuse the CSS-popover menu pattern from
`StreamServerPublicKeysLive` (`hero-ellipsis-vertical` button +
`popovertarget` menu). Disabled buttons don't emit mouse events, so a
`title` tooltip on the Publish button itself may never show — the tooltip
goes on a wrapper element (or a non-disabled element styled as disabled)
instead. When both disabled reasons apply, "Key is already published"
wins.

### What "published" means

A key counts as published iff `key_id` is present. Publish therefore needs
no new column or state tracking — `edit_signing_key_id/2` writes the
returned `key_id` through the existing changeset (trim/normalize +
optimistic lock already handled).

## Risks / Trade-offs

- [Remote outage blocks toggle/remove on published keys] → Intended:
  divergence is worse than a failed click. Errors are surfaced; retries are
  safe because add is idempotent and enable/disable/remove are idempotent
  remote mutations.
- [Remote key deleted out-of-band leaves a stale `key_id`] → Toggle fails
  with a 404 error naming the likely cause; admin clears `key_id` via the
  existing edit control or uses Remove, which tolerates 404.
- [Publish succeeds remotely but the local `key_id` write fails] → Retry
  hits the remote idempotency path and returns the same `key_id`; a repeat
  local write then succeeds.
- [Enable checkbox flicker on remote latency] → The toggle handler only
  updates assigns after the remote response; the checkbox simply re-renders
  its persisted state, no optimistic flip needed.

## Migration Plan

No schema or data changes — `key_id` already exists and continues to mean
"the matching remote public-key record". Deploy is code-only.

## Open Questions

- Whether rename should propagate to the remote record (remote `rename`
  exists) — deferred; trivial to add later via the same orchestration
  pattern.
