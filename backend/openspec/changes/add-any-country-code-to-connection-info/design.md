# Design

## Context

`Applications.ConnectionInfo.execute/1` resolves each `keys` entry by
fetching `Applications.stream_servers(application_id:, country_codes:
codes)` — SQL `WHERE s.country IN codes` grouped by `s.country` into
`%{country => [%StreamServer{}]}` — then rendezvous-selecting one
server per entry from `pools[entry.country_code]`. `"any"` never
matches a stored `country`, so today it is rejected by the alpha-2
regex in `valid_entry?/1` and would be unsatisfiable regardless.

See proposal.md — Why.

## Goals / Non-Goals

**Goals**

- `"any"` resolves through the same pools-map → rendezvous pipeline as
  real codes, adding no second selection path.
- The unsatisfiable check keeps working unchanged for `"any"`.

**Non-Goals**

- `GET /available-countries` — `"any"` is not listed (out of scope).
- `Countries` / `StreamServer.country` — `"any"` is never storable.
- Load-aware or geo-aware selection inside the any-pool.

## Decisions

### `"any"` is a request-level sentinel, not a `Countries` code

`valid_entry?/1` accepts `"any"` next to the alpha-2 regex; the value
is never added to `Countries.codes()`. That registry backs
`validate_inclusion(:country, ...)` on `StreamServer`, so adding it
there would let a server's stored `country` be `"any"`, surface it in
admin country selects, and break `Countries.name/1` / `flag/1`
assumptions. Alternative rejected: putting `"any"` in `Countries`.

### The any-pool is injected as another key in `pools`

`resolve/2` fetches the application's assigned servers and builds
`pools["any"]` from them, so the `unsatisfiable` check and
`rendezvous_select` run unchanged. One query path is preferred:

- **Chosen**: fetch `stream_servers(country_codes: [])` (all assigned
  servers, already grouped by `s.country`) when `"any"` is requested,
  then `Map.put(pools, "any", flattened values)`. Per-country groups
  still resolve real codes; `nil`-country servers land in the
  `pools[nil]` group and join the flattened any-pool.
- **Rejected**: a second `stream_servers` call only for `"any"`. Same
  rows, extra query and branching for no gain — assigned pools are
  small and `keys` is capped at 4.
- **Rejected**: always fetching unfiltered. It would work but
  needlessly widens every non-`"any"` request.

Empty-pool handling: the any-pool is only put in `pools` when
non-empty (or the unsatisfiable check compares against `[]`), so zero
assigned servers → `unsatisfiable` includes `"any"` → 422, matching
the existing all-or-nothing contract.

### Case-insensitivity rides existing normalization

`entry/1` already `String.downcase`s `country_code` before validation,
so `"ANY"`/`"Any"` normalize to `"any"` for free — no new code, and
consistent with `"US"` → `"us"`.

## Risks / Trade-offs

- Clients relying on `"any"` being a 400 now get 200 → flagged
  **BREAKING** in the proposal; accepted as the point of the change.
- `nil`-country ("unplaced") servers can now serve traffic via `"any"`
  → accepted per product decision; assignment to the application is
  the intended gate. If placement should gate too, filter `pools[nil]`
  out — a one-line change, deliberately not taken.
- `(key, "any")` and `(key, "de")` may pin to different servers, and a
  pool change in any country can remap `"any"` keys → same
  deterministic-remapping contract the per-country pools already
  carry; callers pin by `key`, not by geography.

## Migration Plan

Additive API change — deploy normally, no data or config migration.
Rollback is a plain revert; `"any"` requests would return 400 again.

## Open Questions

None — the nil-country inclusion and `available-countries` scope were
resolved during exploration.
