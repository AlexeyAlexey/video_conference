# Proposal

## Why

Phone calls and shared-link conferences hardcode `"us"` as their stream
server resolution country, so credential issuance fails with 422 whenever
the self application has no assigned server placed in `"us"` — including
the common case of servers with no country set at all. The
connection-info endpoint now accepts the `"any"` wildcard (resolving over
the whole assigned pool), so the default resolution country can stop
assuming US placement and instead mean "any assigned server".

## What Changes

- `PhoneCall.country` becomes nullable with no schema default: a stored
  call carries a real ISO alpha-2 country or nothing, and a missing
  country resolves as the `"any"` wildcard when requesting connection
  info. **BREAKING** (behavioral): calls that would previously resolve
  only against US-placed servers now resolve against the whole assigned
  pool.
- `SharedLink` gains a nullable `country` column — the first link-level
  setting — and the same rule applies: an unset country resolves as
  `"any"`, replacing the hardcoded `"us"` seam.
- Both stored `country` fields are validated against
  `Countries.codes()` (ISO alpha-2 codes only): `"any"` is a wire
  sentinel sent to the connection-info endpoint and can never be
  persisted.
- Migration: rebuild `phone_calls` to drop `NOT NULL` on `country`
  (SQLite table rebuild); `ALTER TABLE shared_links` to add the
  nullable `country` column.
- No UI or API changes: `country` is cast in the changesets but no
  caller, controller, or channel passes it — the fields are dormant
  until link/call settings land.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `phone-call-credentials`: the "Calls carry a resolution country"
  requirement changes — a call's country may be absent, and absent
  resolves as `"any"` instead of the `"us"` application default; the
  "never null" clause is dropped.
- `conference-credentials`: the "Country resolved from the shared link"
  requirement changes — the shared link now has a real `country`
  setting, and a link with no country set resolves `"any"` instead of
  `"us"`.

## Impact

- `lib/video_conference/telephone_switchboard/phone_calls/phone_call.ex`
  — drop `default: "us"`, drop `:country` from `validate_required`, add
  `Countries.codes()` inclusion validation.
- `lib/video_conference/telephone_switchboard/phone_calls.ex` — map
  `phone_call.country || "any"` into the connection-info keys.
- `lib/video_conference/telephone_switchboard/shared_links/shared_link.ex`
  — add `field :country, :string`, cast and validate in changesets.
- `lib/video_conference/telephone_switchboard/shared_links/connection_credentials.ex`
  — `link_country/1` reads the column and maps `nil` to `"any"`.
- Two migrations under `priv/repo/migrations/` (phone_calls rebuild,
  shared_links add column).
- Tests asserting the `"us"` default (`phone_calls_test`,
  `shared_links/connection_credentials_test`,
  `shared_link_public_controller_test`) updated to `nil`/`"any"`.
- Servers without a `country` become eligible to serve calls and
  conferences by default — assignment to the application becomes the
  only gate, matching the `"any"` semantics already accepted on the
  connection-info endpoint.
