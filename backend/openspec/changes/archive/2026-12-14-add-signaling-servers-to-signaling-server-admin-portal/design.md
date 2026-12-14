# Design

## Context

The signaling server admin portal is a structural twin of the stream
server admin portal: dedicated `Repo` and migrations directory, email/
password admin auth, its own `EventStore` (same shared
`VideoConference.EventStore` kernel), and LiveView pages behind
`/signaling-server-admin` mirror routes required by the `forward`. The
feature being added is a direct port of
`/stream-server-admin/stream-servers` — see proposal.md for motivation.

## Goals / Non-Goals

**Goals:**

- Mirror the stream-servers registry in the signaling portal: record
  shape, optimistic concurrency, list + per-field edit modals, assign
  view, application filter.
- Follow the *signaling* portal's own conventions where the two portals
  diverge (event naming and coverage).

**Non-Goals:**

- No `cert_hash` field (explicitly excluded — signaling servers don't
  need a stored TLS certificate hash now).
- No API keys, `ApiKeyAuth` pipeline, or `ApiKeySecret` — a follow-up.
- No init/bootstrap mix task.
- No delete operation — servers are non-removable, matching the rule
  applied stream-side.

## Decisions

- **`signaling_servers` schema mirrors `stream_servers` minus
  `cert_hash`.** Fields: `id` (uuid), `name` (required, not unique —
  host is the identity), `description`, `host` (required, unique,
  immutable), `country` (validated against `VideoConference.Countries`,
  see below), `settings` (map,
  kept for parity — free-form, costs nothing, keeps the two registries
  structurally identical), `load` (0–100, default 0), `lock_version`.
  Same changeset split: one create changeset plus per-field edit
  changesets guarded by `optimistic_lock(:lock_version)`.
  - Alternative considered: drop `settings` since nothing reads it.
    Kept for structural parity with `StreamServer`.
- **Join table `signaling_server_applications`** (rather than
  `application_signaling_servers`) — reads server-first like the
  context that owns it. Same shape as `application_stream_servers`:
  composite FK pair, `on_delete: :delete_all`, unique index on the
  pair, `@primary_key false` join schema.
- **Events on every mutation, in this portal's naming style.** The
  stream portal emits only on create/assign/unassign; the signaling
  portal's `Applications` context emits on every mutation, so
  `SignalingServers` does the same: `SignalingServerAdded`,
  `SignalingServerRenamed`, `SignalingServerDescriptionUpdated`,
  `SignalingServerCountryUpdated`,
  `SignalingServerAssignedToApplication`,
  `SignalingServerUnassignedFromApplication` — no `Was` infix, matching
  `ApplicationAdded`/`ApplicationRenamed`. Field-edit events carry the
  new field value plus the post-update `lock_version`, like
  `ApplicationRenamed`. `update_signaling_server_load/2` stays silent
  and unguarded (volatile telemetry), same as the stream side.
  - Alternative considered: exact stream-parity (events only on
    create/assign/unassign). Rejected — diverging from this portal's
    established event-coverage convention would leave its event log
    inexplicably sparse.
- **`SignalingServersLive` is a port of `StreamServersLive`** with the
  cert-hash column/modal/handlers removed: `:index`, `:new`, and
  `:assign` live actions; application filter `DropdownComponent`
  (with "Unassigned"); rename/description/country modals; load rendered
  as a read-only progress bar; literal
  `/signaling-server-admin/...` paths throughout (the main router's
  `forward` hides them from `~p`).
- **`Countries` moves to `VideoConference.Countries`.** The country
  catalog is not stream-server-specific: it is already aliased by
  `TelephoneSwitchboard.SharedLink` and `PhoneCall` in the main app, and
  now by both portals. The module moves from
  `lib/video_conference/stream_servers/countries.ex` to
  `lib/video_conference/countries.ex` with the namespace
  `VideoConference.Countries`; the move is mechanical — five lib files
  and two test files re-alias it, no behavior changes.
  - Alternative considered: keep it under `StreamServers` and reuse
    as-is. Rejected — a stream-namespaced module as the shared country
    model misstates what the data is.
- **Routes + mirror routes.** The portal router gets
  `/signaling-servers`, `/signaling-servers/new`,
  `/signaling-servers/:id/assign` plus the `/signaling-server-admin`-prefixed
  mirror routes — the mirror routes exist solely for
  `Phoenix.Router.route_info/4` during LiveView channel mount (see the
  comment at the bottom of the portal router).
- **Sidebar link after Dashboard, before Applications** — the same
  position "Stream servers" holds in the stream portal sidebar, with
  the same `hero-server-stack` icon. No sub-items (no API keys page).

## Risks / Trade-offs

- **`load` has no writer.** This portal has no API for servers to
  report load, so the column stays 0 until a follow-up adds one → kept
  deliberately for parity; the spec documents it as volatile telemetry.
- **Moving `Countries` touches unrelated files.** The re-alias in the
  stream portal and telephone-switchboard code is pure rename churn →
  accepted; it is mechanical and covered by the existing test suite.
- **Six new event modules is more ceremony than the stream side.**
  It's the portal's own convention and keeps the event log complete →
  accepted.

## Migration Plan

One migration in `priv/signaling_server_admin_portal_repo/migrations/`
creates `signaling_servers` (with `lock_version` and a unique `host`
index up front — the stream table gained these later; the signaling
table starts with them) and `signaling_server_applications` with a
unique composite index. Backward compatible: additive tables only,
rollback is a standard `drop table`.
