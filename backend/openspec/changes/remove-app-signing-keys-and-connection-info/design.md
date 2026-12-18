# Design

## Context

See proposal.md — Why. The app-signed-JWT flow was replaced by
portal-signed `connection-credentials` tokens; three feature verticals
remain as dead code:

- `connection-info` — superseded by `connection-credentials` (adds
  `stream_type`, `participant_id`, and the signed `token`/`uri`).
- App signing keys (`/admin/stream-service/apps/signing-keys`) — local
  JWT key pairs that published public halves to the remote portal.
- App stream server public keys
  (`/stream-server-admin/applications/stream-server-public-keys` +
  `/api/application/public-keys/*`) — the remote records the publish
  flow targeted; stream servers now verify JWTs against portal signing
  keys via `GET /api/stream-server/public-key`.

## Goals / Non-Goals

**Goals**

- Delete the three verticals end to end: routes, controllers,
  LiveViews, context functions, schemas, event modules, REST client
  functions, fixtures, tests, init tooling, docs.
- Drop the two now-dead tables (`stream_service_signing_keys`,
  `stream_server_public_keys`).
- Leave `connection-credentials`, `available-countries`, and
  `stream-server/public-key` behavior untouched.

**Non-goals**

- No replacement features — this is pure removal.
- No data migration of stored keys/events; history stays in the
  append-only event store, secrets die with the dropped table.
- `ConnectionInfoController` keeps its name — only its `show` action
  is removed; renaming the module that serves `available-countries`
  is out of scope.

## Decisions

### D1: Drop both tables via new migrations

`stream_service_signing_keys` (main `Repo`) and
`stream_server_public_keys` (`StreamServerAdminPortal.Repo`) hold only
feature data for the removed verticals — encrypted private keys that
nothing can use and public-key records nothing verifies against.
Dropping matches "remove the backend part" completely. Old migrations
that created the tables are untouched (history stays reproducible).

- Alternative: keep orphaned tables — rejected; leaves dead schema and
  stored ciphertext forever, and every future reader must re-derive
  that the tables are unused.

### D2: Remove all dead `RestAPI` helpers

`StreamService.RestAPI` keeps only `connection_credentials`. The
`connection_info`, `available_countries`, and five `public-keys`
functions have zero callers once the signing-keys code is gone
(`connection_info` and `available_countries` were already dead).

- Alternative: keep `available_countries` since its remote endpoint
  survives — rejected; dead code with a spec contract is worse than no
  code; re-adding it is one function if ever needed.

### D3: Event-listener tests repoint to a surviving event

The event-store listener tests subscribe test listeners to
`StreamServerPublicKeyWasAdded` and build events via the
`stream_server_public_key_fixture`. With the event modules deleted,
the tests repoint to `ApplicationWasAdded`/`application_fixture` —
identical coverage of listener mechanics, no dependency on removed
code.

### D4: `self_app_fixture` sheds its signing key

~40 tests call `self_app_fixture()` for `self_credential` +
`stub_connection_credentials` flows; the embedded
`real_signing_key_fixture` was only needed when tokens were minted
locally. The fixture keeps the enabled self app + API key, drops key
generation.

### D5: Init tooling loses the publish step

`mix init.admin.signing_key` exists solely to publish the self app's
signing key — deleted. `mix init.admin.stream_service` drops its
`generate_signing_key` step and `--algorithm` option;
`init.sh` drops step 4/4 and the `--algorithm` flag;
`init.stream_server_admin.stream_server`'s "Next:" hint stops
pointing at the deleted task.

## Risks / Trade-offs

- **Historical events reference deleted modules** — stored `events`
  rows in the portal DB carry `...StreamServerPublicKeyWasAdded` type
  strings; decoding them would fail if a listener ever replayed them.
  No listeners are configured (`event_listeners: []` in every env);
  the risk is documented rather than migrated. → Mitigation: accept —
  any future listener starts from its own cursor position; a full
  replay would need filtering.
- **External `aak_` clients** calling removed endpoints get 404 — the
  only known consumer was this codebase's own `RestAPI`. → Mitigation:
  README endpoint table updated in the same change.
- **Stale dev databases** — devs with populated tables lose them on
  migrate. → Mitigation: data was feature-bound; `init.sh` re-seeds
  everything needed.

## Migration Plan

1. Deploy code + run `mix ecto.migrate` (both repos) — drops
   `stream_service_signing_keys` and `stream_server_public_keys`.
2. Rollback: `mix ecto.rollback` restores empty tables; code rollback
   restores the features (data is not recoverable — acceptable per
   D1's rationale).

## Open Questions

None — scope, table-drop, and dead-helper decisions were resolved
during exploration.
