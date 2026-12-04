# Design

## Context

`PhoneCall.country` is a `null: false` string column with a schema-level
`default: "us"`; `PhoneCalls.connection_info_keys/2` passes it straight
through as `country_code`. `SharedLink` has no country column —
`SharedLinks.ConnectionCredentials.link_country/1` returns `"us"` as a
deliberate seam. The connection-info endpoint accepts ISO alpha-2 codes
or the `"any"` wildcard (whole assigned pool, including servers with no
`country`). See proposal.md — Why.

## Goals / Non-Goals

**Goals**

- `nil` stored country → `"any"` on the wire; `"any"` is only ever a
  request sentinel, never a persisted value.
- `SharedLink.country` becomes the real settings field the seam comment
  anticipated, same nil→`"any"` rule as `PhoneCall`.
- Stored values restricted to `Countries.codes()` so typos and the
  wildcard are rejected at the changeset, not at the remote 422.

**Non-Goals**

- No UI or API surface: no endpoint, channel message, or form accepts a
  `country` param; every attrs map reaching the changesets is built
  internally (verified — raw `params` never reach `SharedLink`
  changesets).
- `init.stream_server_admin.stream_server`'s `--country` default stays
  `"us"` — that's server *placement*, orthogonal to request resolution.
- Backfilling or rewriting existing `phone_calls` rows — see Migration
  Plan.

## Decisions

### `nil` maps to `"any"` at the request seam

Both contexts keep a stored-or-nothing column and translate at the one
place `country_code` is built: `phone_call.country || "any"` in
`connection_info_keys/2`, `shared_link.country || "any"` in
`link_country/1`.

- **Chosen**: nil-means-wildcard. The DB only holds real ISO codes; the
  sentinel can't leak into storage, and dropping `"us"` removes the
  schema default entirely.
- **Rejected**: storing `"any"` in the column. Keeps `NOT NULL` (no
  phone_calls rebuild) but redefines the column from "a country" to "a
  resolution directive", lets a non-ISO value persist, and invites
  `Countries`-backed pickers to accidentally offer `"any"` as a stored
  value — the same boundary the connection-info change drew for
  `StreamServer.country`.

### `phone_calls` gets a table-rebuild migration

SQLite can't relax `NOT NULL` via `ALTER COLUMN`, so making `country`
nullable repeats the pattern already used by
`20261202100000_add_country_to_phone_calls.exs`: create
`phone_calls_new` with `country :string` (nullable), copy rows, drop,
rename, re-add the `called_at` index. `shared_links` only needs
`alter table ... add :country, :string` — SQLite supports `ADD COLUMN`
for nullable columns.

### `:country` stays castable but dormant

`PhoneCall.changeset` already casts `:country` and `call_to/1` already
merges it — unchanged, just losing `validate_required`. `SharedLink`
gets `:country` added to the `changeset/3` and `generate_changeset/3`
cast lists. No caller passes it today; the field is writable only by
context code (fixtures, future settings mutations), mirroring the
posture `PhoneCall.country` already carries.

### `validate_inclusion(:country, Countries.codes())` on both schemas

Same constraint `StreamServer` applies — stored country is a supported
ISO code or absent. `"any"` and invalid codes become changeset errors
instead of persisted garbage that only fails downstream at the remote
endpoint.

## Risks / Trade-offs

- Unplaced (`nil`-country) servers now serve calls and conferences by
  default → accepted; assignment to the application is the intended
  gate, consistent with the `"any"` semantics already shipped on the
  connection-info endpoint.
- Existing `phone_calls` rows keep `'us'` → harmless: `income` lookups
  only see calls inside a 30-second pending window, so stale rows never
  reach resolution.
- `(key, "any")` pins to a server chosen from the whole pool — a pool
  change in any country can remap it → same deterministic-remapping
  contract per-country pools already carry.

## Migration Plan

Two migrations in one deploy: rebuild `phone_calls` (nullable `country`)
and add `shared_links.country`. Both are additive/relaxed — old rows
keep their values, nothing is rewritten. Rollback is a plain revert;
`"any"` would only reappear in rows written while the new code ran
(and there are none — no caller writes `country` yet).

## Open Questions

None — castable-but-dormant and the `Countries` validation were
resolved during exploration.
