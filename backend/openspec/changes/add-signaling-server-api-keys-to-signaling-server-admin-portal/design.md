# Design

## Context

The signaling server admin portal (`/signaling-server-admin`, own Repo,
own migrations under `priv/signaling_server_admin_portal_repo`) manages
applications and signaling servers, both `lock_version`-guarded and
event-sourced. It has no API-key credential of any kind and no `:api`
pipeline. The stream server admin portal already solved the same
problem: `stream_server_api_keys` + `ApiKeySecret` +
`StreamServerApiKeysLive` (change `add-stream-server-api-keys`), and
`ApiKeyAuth` (change
`add-endpoint-to-get-public-key-by-remote-stream-server`). This change
mirrors that implementation with signaling names and a `sigak` scope
prefix.

See proposal.md — Why for motivation.

## Goals / Non-Goals

**Goals:**

- A `signaling_server_api_keys` record per signaling server with
  hashed-only secrets, one-time plaintext display, and `lock_version`
  concurrency.
- A single-owner, server-filtered admin page with per-field editing,
  mirroring `StreamServerApiKeysLive`.
- An `ApiKeyAuth` plug and `:api` pipeline ready for remote-facing
  endpoints.

**Non-Goals:**

- No routed API endpoints — the first endpoint change adds its own
  `pipe_through [:api, ApiKeyAuth]` scope.
- No application API keys on this portal (signaling `Applications` has
  no credential scope today).
- No key deletion from the UI (revocation = disable).
- No event-store emission for API key mutations (credentials are not
  domain state; mirrors the stream server API keys).
- No `has_many :api_keys` association on `SignalingServer` (the stream
  side doesn't have one either; the FK lives on the key).

## Decisions

### Mirror the stream server implementation wholesale

Same table shape, same schema/changeset layout, same context function
set, same LiveView structure, same sidebar sub-item. Rationale: the two
portals are deliberately parallel codebases, and the stream
implementation is already spec'd, tested, and reviewed. Alternatives
considered: extracting a shared module across both portals (rejected —
the portals are isolated by design, each with its own Repo; sharing
code would couple their evolution); a leaner variant without
`lock_version` or `prefix` (rejected — both proved useful on the stream
side and cost little).

### `sigak` env prefix

Stream server keys use `ssak`; the signaling scope needs its own
`env_prefix` so a leaked key is identifiable and the plug's dispatch
table stays unambiguous when more scopes appear. `sigak` = "signaling
api key". A `ssak_` or `aak_` secret presented to this portal is an
unrecognized `env_prefix` and gets the same 401 as any other failure —
correct, since the portals have separate credential databases.

### `ApiKeyAuth` single-scope dispatch

The plug mirrors
`VideoConferenceWeb.StreamServerAdminPortal.ApiKeyAuth` structurally —
read `x-api-key`, split `env_prefix_prefix_id_random`, cast
`prefix_id` as UUID, look up the credential by its stored
`env_prefix <> "_" <> prefix_id`, require `enabled`, bcrypt-verify —
but its dispatch table knows only `"sigak"`, mapping to
`SignalingServers.get_signaling_server_api_key_by_prefix/1`. Unknown
prefixes still run `Bcrypt.no_user_verify()` so a prefix miss costs the
same as a hit. Success assigns
`conn.assigns.api_credential = {:signaling_server, %ApiKey{}}`;
endpoints pattern-match that tuple to authorize (the plug
authenticates, the endpoint authorizes — same split as the stream
side).

### `:api` pipeline without a routed scope

The router gains the `:api` pipeline (`accepts: ["json"]`) and the
plug module, but no `scope ... pipe_through [:api, ApiKeyAuth]` block —
an empty scope routes nothing and would only signal intent the spec
already records. The first endpoint change adds the scope with its
routes. The plug is exercised directly in plug-level tests
(`conn(:get, "/")` through `ApiKeyAuth.call/2`), the same way
`api_key_auth_test.exs` covers the stream plug.

### Table and index shape

`signaling_server_api_keys`: `id` binary_id PK, `signaling_server_id`
FK `on_delete: :delete_all` NOT NULL, `name` NOT NULL, `prefix` NOT
NULL, `hashed_api_key` NOT NULL, `description` text, `enabled` default
true NOT NULL, `lock_version` default 1, timestamps. Unique index on
`prefix`; unique index on `(signaling_server_id, hashed_api_key)`.
Names are deliberately not unique — only the hashed secret is unique
per server. `on_delete: :delete_all` mirrors the stream FK even though
signaling servers are not deletable today; it keeps the schema correct
if that ever changes.

### One shared `ApiKeySecret` for the portal

`SignalingServerAdminPortal.ApiKeySecret` mirrors the stream module:
`generate/2`, `prefix/2`, `hash/1`, `verify/2`. Only
`SignalingServers.create_signaling_server_api_key/1` calls it now
(passing `"sigak"`), but owning generation in one module keeps the door
open for an application-key scope later without refactoring — the same
reason the stream side has it.

### Page mirrors `StreamServerApiKeysLive`

Required searchable `DropdownComponent` filter ("name (host)", no
"all" option, `?signaling_server_id=` push_patch), select-a-server
prompt state, one-time secret banner, add modal with read-only server,
rename/description modals, immediate enabled checkbox, `lock_version`
stale errors via `stale_error_field`. Sidebar "Signaling servers" gains
an "API keys" sub-item; router gains the live route plus the
`/signaling-server-admin`-prefixed mirror route required for LiveView
mount resolution under `forward`.

## Risks / Trade-offs

- **Auth machinery ships with no consumers** → the plug is dead code
  until the first endpoint lands. Mitigated by plug-level tests covering
  the full failure matrix, and by the spec contract (`signaling-server-api`)
  that fixes the `X-API-Key` behavior before any endpoint depends on it.
- **Copy drift** — two near-identical implementations can diverge →
  accepted deliberately; the portals evolve independently by design and
  the stream version is the reference to diff against.
- **Lost secrets are unrecoverable** → same invariant as the stream
  side; the UI states it at creation time and re-issuing a key is the
  remedy.
