# Proposal

## Why

Applications that do not care which country a stream server sits in
currently cannot express that: every `connection-info` entry must name
a concrete ISO alpha-2 `country_code`, and `"any"` is explicitly
rejected as malformed. A wildcard lets an application pin a `key` to
one deterministic server drawn from its entire assigned pool instead
of forcing a per-country request.

## What Changes

- `POST /stream-server-admin/api/application/connection-info` accepts
  `"any"` as a `country_code` value, matched case-insensitively and
  normalized to `"any"` like other codes (`"ANY"` resolves as `"any"`).
- An `"any"` entry resolves against the pool of **all** stream servers
  assigned to the application — including servers with no `country`
  set — via the same rendezvous (HRW) selection per `key`.
- `"any"` is unsatisfiable only when the application has no assigned
  stream servers at all; then the whole request fails `422` naming
  `"any"` in `country_codes`, per the existing all-or-nothing rule.
- The response echoes `country_code: "any"` in the resolved entry.
- `GET /available-countries` is unchanged — `"any"` is a request-side
  wildcard, not a server country, and is out of scope there.
- `Countries` and `StreamServer.country` validation are unchanged —
  `"any"` is never a storable server attribute.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `application-connection-info`: the `country_code` validation
  requirement gains `"any"` as an accepted value, and resolution gains
  a wildcard pool covering every assigned stream server regardless of
  stored `country`.

## Impact

- `lib/video_conference/stream_server_admin_portal/applications/connection_info.ex`
  — `valid_entry?/1` accepts `"any"`; `resolve/2` builds the any-pool
  from the application's full assigned server set.
- Tests: `connection_info_test.exs` (context) and
  `connection_info_controller_test.exs` (HTTP) — `"any"` leaves the
  malformed-input cases and gains acceptance/422 coverage.
- No changes to the router, JSON views, `ConnectionInfoValidations`
  (shape-only), `available-countries`, or the `Countries` registry.
- **BREAKING** for clients that relied on `"any"` being rejected with
  `400` — it now resolves successfully when servers are assigned.
