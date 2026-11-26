# Design

## Context

`TelephoneSwitchboard` issues shared-link conference credentials today by
building `switchboard_{type}_uri` from `:stream_server` env config
(`HTTP3_SERVER_HOST/PORT/CERT_HASH`) — one hardcoded server for
everything (`ConnectionCredentials.uri/0`, `stream_server_hash/0`). The
stream server admin portal, embedded in this codebase, already maintains
the server registry and exposes a `connection-info` endpoint (`aak_`
auth) that today resolves `country_codes` to the least-loaded assigned
server per code. The admin portal's `StreamService` context already
stores remote app `host` + encrypted `aak_` secrets and ships the
matching `RestAPI` client — with no production callers of
`connection_info` yet. See proposal.md — Why.

## Goals / Non-Goals

**Goals:**

- Route shared-link conferences to servers resolved via the portal REST
  API, pinning every `(link_id, stream type)` pair so all participants
  of a type land on the same server.
- All participants sharing a `key` and `country_code` resolve to the
  same stream server — pinning is fully deterministic and nothing is
  persisted.
- Credentials come from the admin-registered "self" stream service app —
  `host` + encrypted `aak_` secret — no new env vars.
- `country` is resolved from the shared link's settings — `"us"` until
  a link-level setting exists (link settings are out of scope).
- Public response shape (`stream_server_*_uri`, `*_cert_hash`,
  `participant_id`) is unchanged.

**Non-Goals:**

- Phone-call credential flow (`PhoneCalls`, `PhoneSocket`) — keeps the
  env-configured server.
- Frontend changes, geo-IP detection, or server-side user settings.
- Participant load feedback into the portal's `load` metric.
- Backward compatibility of the portal `connection-info` contract — the
  GET + `country_codes` form is replaced outright (internal `aak_` API).

## Decisions

### 1. `connection-info` becomes POST with a `keys` list

`POST /stream-server-admin/api/application/connection-info` accepts a
JSON body `{"keys": [{"key": "...", "country_code": "us"}, ...]}`. A
list of `{key, country}` pairs does not fit repeated query params
cleanly, and the caller needs both pins and countries per item, so the
endpoint moves from GET to POST. The `aak_` credential, 401/422 error
contract, and `available-countries` GET are unchanged.

Validation: `keys` is required, 1–16 entries; each `key` a non-empty
string unique within the request; each `country_code` an alpha-2 code
normalized to lowercase. Violations → 400. Any unsatisfiable
`country_code` fails the whole request with 422 naming the codes — no
partial results.

### 2. Stateless rendezvous selection per key

Resolution is stateless — nothing is persisted. For each entry the
endpoint selects one server from those assigned to the application in
that entry's country by hashing `key` together with each server's
identity and taking the highest-ranked server (rendezvous/HRW
selection), ignoring `load`.

The same `(application, key, country, pool)` always yields the same
server, so every participant resolving the same `(link, type)` key with
the same country pins to the same server — the core guarantee. A
different country resolves from its own pool and may pick a different
server. When the pool changes, only keys mapped to the departed server
move — and all of them move to the *same* replacement, so a conference
migrates as a unit on the next resolution instead of splitting.

Why HRW over `hash(key) mod N` or least-loaded: uniform spread per key,
minimal remap on membership changes, and no stored state to go stale.
A persisted room registry was considered and rejected — the caller's
country is stable per link, so a stored pin adds little over hash
determinism; least-loaded and in-memory pins were rejected earlier
(two calls at different loads, or a restart, can split a conference).

### 3. No room identifier; token claims are unchanged

The response carries no `room_id` and none is generated — the `key`
itself is the pin, and the room a participant joins is identified by
the token claim, not by a portal-issued id. Participant tokens keep
today's room claim format
(`"conference/#{type}/#{link_id}"`), so the stream server sees no
contract change and stream types stay in pairwise-distinct rooms as
they do now. A portal-issued room identity can be added later if a
stream-server-facing need arises.

### 4. "Self" app = a flag on `stream_service_apps`

`self :boolean, default: false` + partial unique index
`(self) WHERE self AND deleted_at IS NULL` — at most one live self app,
enforced in changeset and index. A per-row toggle on the apps page sets/
clears it. `StreamService.self_credential()` reuses the existing
enabled-key query + `decrypt_api_key` to return `{:ok, host, secret}` or
`{:error, :no_self_app | :no_enabled_api_key}`.

Alternatives rejected: exactly-one-app convention (this admin portal can
legitimately manage several remote apps — ambiguity); matching `host` to
the endpoint URL (canonicalization/proxy brittleness); env `APP_ID`
(contradicts the UI-managed setup).

### 5. The call is REST even when self-hosted

The conference flow calls `{self.host}/stream-server-admin/api/...`
through `StreamService.RestAPI` — the same code path whether the portal
is this deployment or a remote one. In dev the app's `host` is simply
`http://localhost:4000`. An in-process shortcut was rejected: two code
paths for one behavior, and it would hide auth/pool wiring bugs that the
aak_ path exercises.

`RestAPI.connection_info` becomes
`connection_info(host, secret, keys)` issuing a `POST` with JSON body
`%{keys: keys}` — the only callers are this codebase's tests, so the
signature can change freely.

### 6. One key per stream type; credentials map by key

`SharedLinks.provide_credentials` resolves once per request: builds
`keys = for type <- stream_types, do: %{key: "#{link_id}/#{type}",
country_code: country}` where `country` comes from the shared link's
settings — `"us"` today since link-level settings are out of scope —
and calls `self_credential()` + `RestAPI.connection_info/3`. Each
type's `switchboard_{type}_uri` and `switchboard_{type}_server_cert_hash`
come from the entry for that type's key, so different types may land on
different servers — pinning is per `(link, type)`, which is what keeps
participants able to see and hear each other while letting types spread
across the pool.

`ConnectionCredentials.for` keeps its token-claim inputs
(`host: "local"` claim, participant id, `conference/#{type}/#{link_id}`
room claim) but receives the resolved `url` and `cert_hash` per stream
type instead of reading env config inside `uri/0`/`host/0`. Internal
map keys (`switchboard_*`) and the JSON mapping are untouched;
`cert_hash` absent → `nil` in the response.

### 7. Error mapping

- Remote 422 (country unsatisfiable) → `{:error, _}` surfaced as 422.
- No self app / no enabled key / decrypt failure / remote 401 / remote
  400 / transport failure → logged and surfaced as 503 via the fallback
  path.
- Link/password checks unchanged (404 / rejection before any remote call).

### 8. Test strategy

Outgoing calls stub via the existing
`Application.get_env(:video_conference, :stream_service_rest_api)` Req
`plug:` hook — same client, same injection point. Portal-side keyed
selection is unit-tested on `Applications.ConnectionInfo` with an
assigned pool (determinism, HRW remap on removal),
and `ConnectionInfoController` request tests cover the POST body
validation (bad `keys`, duplicate `key`, malformed `country_code` →
400). Controller tests cover error mapping and the room-claim format;
`StreamService` tests cover the `self` uniqueness constraint and
`self_credential/0`.

## Risks / Trade-offs

- **Self-request in the single-deployment case** — the app calls its own
  endpoint over HTTP; `host` must be a URL the BEAM can reach (in prod,
  the external HTTPS URL or a loopback address). → Document in README;
  misconfiguration surfaces as a clear 503, not silent wrong-server
  routing.
- **`load` no longer influences placement** — pinned distribution is
  uniform-by-hash in expectation but blind to hot spots; the `load`
  metric stays for future use (e.g. filtering the pool before hashing).
- **Different stream types may land on different servers** — intended:
  pinning is per `(link, type)`, which still guarantees every
  participant of a type sees all the others while spreading load across
  the pool. Cross-type correlation (audio+video of one conference on the
  same box) is no longer guaranteed.
- **No registry** — with nothing persisted, the portal cannot answer
  "which room lives where" for audit or debugging, and a changed pool
  remaps live conferences rather than leaving them pinned. Accepted
  because HRW remaps all participants of a key identically — the
  conference moves as a unit on its next resolution.
- **`link_id` travels inside `key` in a POST body** — it is already the
  URL segment of the public credentials endpoint, so no new exposure,
  and the body avoids putting it in query-string logs.
- **Unmarked/misconfigured self app breaks all conferences** — 503 by
  design, not a silent fallback to `HTTP3_SERVER_*`, so misconfiguration
  is loud and fixable in the UI.
- **Breaking the portal contract** — the endpoint is internal
  (`aak_`-authenticated) and its only client is this codebase's
  `RestAPI`, so GET removal is safe; any external user of the old form
  must migrate to `keys`.

## Migration Plan

1. One migration: `stream_service_apps.self` (bool, default false) +
   partial unique index in the main repo.
2. Single release ships the portal POST endpoint, self flag + UI, the
   RestAPI POST client, and the new credential resolution — all in one
   codebase, so no call-order dependency.
3. Operator setup (document in README): create the application in
   `/stream-server-admin`, assign country-tagged servers, mint an `aak_`
   key; create the stream service app in `/admin/stream-service/apps`
   with the same UUID and this deployment's base URL, mark it `self`,
   paste the `aak_` secret into its API keys. Until done, conference
   credentials return 503.
4. Rollback: redeploy previous code — `self` column is inert and
   `HTTP3_SERVER_*` remains configured for the phone-call flow.

## Open Questions

- Whether `load` is currently fed by real stream-server telemetry — it
  no longer affects resolution; kept only for future pool filtering.
- Link-level settings (including the stored `country`) are designed in
  a separate change — `country` resolves through the link's settings
  seam and defaults to `"us"` until that lands.
