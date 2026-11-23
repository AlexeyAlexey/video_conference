# Design

## Context

The remote stream service already exists as `StreamServerAdminPortal` (own
Repo, own migration tree): applications own `aak_` API keys whose plaintext is
shown once at creation and persisted only as a bcrypt hash, and it serves
`GET /stream-server-admin/api/application/connection-info` and
`GET /stream-server-admin/api/application/available-countries` authenticated
by the `X-API-Key` header. See proposal.md — Why for motivation.

This change adds the *client side* of that API to the main admin portal
(`/admin`, main `VideoConference.Repo`): a registry of remote apps and their
secrets, a `RestAPI` scope that calls the remote API, and management UI.

## Goals / Non-Goals

**Goals:**

- Persist remote app identities (`stream_service_apps`) and their `aak_`
  secrets (`stream_service_app_api_keys`) in the main database.
- Encrypt secrets at rest and wipe them on delete.
- `AdminPortal.StreamService.RestAPI` — a Req-based client for the two
  remote application endpoints, parameterized by app `host` and a key's
  decrypted secret.
- Admin UI with per-field editing, `lock_version` optimistic locking, and
  soft delete, mirroring `/stream-server-admin/applications` conventions.

**Non-Goals:**

- Any consumer of `RestAPI` (call flow, phone country resolution, etc.).
- Remote validation on save: the portal never checks that an app id, host,
  or pasted secret actually works against the remote service.
- Restore/undelete UI, key enable/disable flags, descriptions.

## Decisions

### Local registry mirrors remote applications, it does not sync

`stream_service_apps.id` is custom entry: the admin pastes the remote
application's UUID. There is no "list applications" endpoint on the remote
API, so the registry cannot be discovered — it must be entered. Names are
local labels; uniqueness (among live rows) keeps the API Keys dropdown
unambiguous. `host` stores the full base URL (scheme + host + optional port)
so different apps can live on different stream service deployments; `http`
is permitted for local dev.

*Alternative:* a single global `STREAM_SERVICE_URL` env config — rejected
because it would tie every registered app to one deployment.

### Secrets are pasted, encrypted — never generated or hashed

`aak_` secrets are minted only by the remote portal (it alone holds the
bcrypt hash to verify against). The admin flow: create the key remotely,
copy the once-shown secret, paste it into the admin portal. Because the
plaintext must go back out on the wire as `X-API-Key`, it is stored
reversibly encrypted — AES-256-GCM via the existing
`AdminPortal.StreamServers.KeyEncryption` module (same
`SECRET_KEY_TO_ENCRYPT_PRIVATE_KEY` secret), not hashed.

The plaintext is shown nowhere after save: the keys list displays only the
name and a masked identifier. Per the user's schema there is no `prefix`
column; the masked display derives from the decrypted value in memory only,
and after deletion there is nothing left to display.

*Alternative:* store the `aak_<prefix_id>` lookup prefix as a column —
rejected by the user to keep the schema minimal.

### Soft delete with `deleted_at`; key deletion wipes `api_key`

Both tables get `deleted_at :utc_datetime_usec` (matching the event-store
`streams` convention) and `lock_version`. All list/get queries filter
`is_nil(deleted_at)`. Deleting a key is an update that sets `deleted_at`
and nulls `api_key` — a deleted row carries no usable secret. Deleting an
app is always allowed and cascades: its keys are soft-deleted and their
`api_key` wiped in the same transaction, leaving no orphaned secrets.

App-name uniqueness uses a partial unique index
(`WHERE deleted_at IS NULL`) so a deleted app's name can be reused.
Keys carry an `enabled` flag (default `true`); a partial unique index
on `stream_service_app_id` (`WHERE enabled AND deleted_at IS NULL`)
enforces at most one enabled live key per app — enabling or adding a
second enabled key fails on the `enabled` field.

*Alternative:* block app deletion while live keys exist — rejected by the
user; cascade is consistent with the wipe-on-delete rule.

### Per-field edits, no whole-row form

Following `/stream-server-admin/applications`: each mutable field gets its
own changeset and UI control (rename pencil, edit-host pencil, delete
button with confirmation). `api_key` and app `id` are immutable after
creation — rotation means add new key + delete old. Every update uses
`optimistic_lock(:lock_version)` with `stale_error_field: :lock_version`,
surfacing stale-write failures as form errors rather than exceptions.

### `RestAPI` as a nested scope of the context

```elixir
defmodule VideoConference.AdminPortal.StreamService do
  defmodule RestAPI do ... end
end
```

`RestAPI` takes a `host` (the remote service's base URL, e.g. a
registered app's `host`) and the decrypted `aak_` secret string, and
exposes `connection_info/3` (host, api_key, country_codes) and
`available_countries/2` (host, api_key) — thin wrappers over Req with
the `X-API-Key` header, mapping remote 200/400/401/422 bodies to
`{:ok, _}` / `{:error, status, body}` tuples. No DB access, no
retry/cache layer; no consumer yet.

### Routes and sidebar follow the `/admin` forward conventions

`/admin/stream-service/apps` (+ `/new`, `/:id/edit` if a full-page form is
kept — per-field editing may render modals on index instead) and
`/admin/stream-service/apps/api-keys?app_id=` inside the `:admin` live_session,
each with an `/admin`-prefixed mirror route for LiveView `route_info`
resolution (same caveat as every existing admin route). Sidebar gains a
"Stream Service" item with "Apps" and "API Keys" sub-items in
`admin_components.ex`. The API Keys filter uses `DropdownComponent`
(searchable, options = app names), never a native `<select>`.

## Risks / Trade-offs

- [Encrypted secrets at rest depend on one env secret] → same model as
  stored stream server private keys; rotating
  `SECRET_KEY_TO_ENCRYPT_PRIVATE_KEY` would orphan stored `aak_` secrets —
  acceptable, keys can be re-pasted.
- [Custom-entry app ids can be typos] → UUID format is validated; no remote
  check exists anyway. A future "test connection" action (a RestAPI
  consumer) would close this gap.
- [Cascade delete wipes many secrets in one click] → delete confirmation
  modal names the app; secrets are re-pasteable from the remote portal.
- [No consumer exercises `RestAPI` in this change] → covered by unit tests
  against a stubbed/plug test server (e.g. `Req` test plugs or
  `Plug.Test` + `Bypass`-style stub) rather than the real remote.
