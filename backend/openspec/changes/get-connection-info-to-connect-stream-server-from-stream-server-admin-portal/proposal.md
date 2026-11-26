# Proposal

## Why

Shared-link conference credentials are built from a single stream server
hardcoded in `HTTP3_SERVER_*` environment config: every conference, every
participant, always the same server. The stream server admin portal already
maintains a registry of stream servers with countries, load, and
per-application assignments, and already exposes a `connection-info` API —
the conferencing side simply does not use it. Worse, naive adoption would
break conferences: the room `conference/{type}/{link_id}` lives on exactly
one stream server, so participants resolved to different servers could never
see each other.

## What Changes

- `POST /conference/public/shared_link/conference_credentials/:link_id`
  resolves the stream server through the stream server admin portal
  `connection-info` REST endpoint instead of the `:stream_server` env
  config, resolving `country` from the shared link's settings (`"us"`
  until link-level settings exist — they are out of scope).
- The resolution call authenticates as this deployment's *self* stream
  service app — its `host` and enabled `aak_` secret (stored encrypted in
  the admin portal registry) — and sends one `key` per stream type
  (`link_id` combined with the type) so every `(link, type)` pair is
  pinned to a server.
- **BREAKING (portal API):** the `connection-info` endpoint becomes
  `POST` with a JSON body `{"keys": [{"key", "country_code"}, ...]}` —
  the `GET` + `country_codes` form is replaced. Each entry selects its
  server deterministically over that entry's country pool (rendezvous
  hashing on `key <> server.id`), ignoring `load`.
- Each keyed response entry echoes its `key` and resolves
  deterministically — the same `(application, key)` always yields the
  same server while the assigned pool is stable. Nothing is persisted:
  pinning is pure rendezvous hashing, so a pool change remaps affected
  keys to the same replacement for every participant.
- Stream service app records gain a `self` flag marking the app record
  that represents this deployment; at most one non-deleted app may carry
  it, and admins toggle it on the apps page.
- `StreamService.RestAPI.connection_info` becomes a POST call taking a
  `keys` list.
- `ConnectionCredentials` builds each `switchboard_{type}_uri` from the
  entry resolved for that type's `key` (`url`, `cert_hash` — `nil` when
  absent); token claims keep the existing
  `conference/#{type}/#{link_id}` room format and the public JSON
  response shape is unchanged.
- **Deployment change** (not an API break): shared-link conferences no
  longer consult `HTTP3_SERVER_*`; the env config remains for the phone
  call flow, which is out of scope. Operators must register the app +
  servers + `aak_` key in the portal and mark the stream service app as
  self, or credential issuance fails.

## Capabilities

### New Capabilities

- `conference-credentials`: issuing shared-link conference credentials
  that resolve each stream type's stream server through the stream
  service app's portal `connection-info` API — country resolved from
  the shared link's settings with a `"us"` default, routing pinned per
  `(link, stream type)` so every participant of a type lands on the same
  server — and surfacing resolution failures to the caller.

### Modified Capabilities

- `application-connection-info`: the endpoint becomes `POST` accepting a
  `keys` list of `{key, country_code}` pairs, selects each entry's
  server deterministically by `key`, and echoes `key` per entry —
  replacing the `GET` + `country_codes` least-loaded contract.
- `stream-service`: app records gain a unique `self` flag identifying
  this deployment, exposed on the apps page; the REST client calls
  `connection-info` via POST with a `keys` list.

## Impact

- `lib/video_conference/telephone_switchboard/{shared_links,connection_credentials}.ex` —
  resolve-then-build credential flow; `uri`/`cert_hash` inputs replace env
  reads for conferences, and `country` is resolved from the shared link
  (`"us"` default).
- `lib/video_conference/stream_server_admin_portal/applications{,/connection_info}.ex`
  and `.../controllers/connection_info_controller.ex` — `key` param and
  deterministic selection.
- `lib/video_conference/admin_portal/stream_service{,/rest_api,/stream_service_app}.ex`,
  a migration (`self` flag + partial unique index), and
  `.../admin_portal/live/stream_service_apps_live*` for the UI marker.
- Public API surface: `conference_credentials` request/response shape is
  unchanged; portal `connection-info` is replaced — `GET` +
  `country_codes` out, `POST` + `keys` in (internal `aak_` API; the only
  client is this codebase).
- Phone-call credentials (`PhoneCalls.connection_credentials`,
  `PhoneSocket` flows) are untouched and keep the env-configured server.
