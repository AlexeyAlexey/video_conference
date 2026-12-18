# Design

## Context

`SharedLinks.generate_link_id/1` mints `sha256(phone_id <> UUID) |>
Base.encode16()` — 64 hex chars — taking the scope only to salt the
hash. `link_id` is an unvalidated `:string` column whose only
uniqueness guarantee is the composite index
`unique_index(:shared_links, [:phone_id, :link_id])`, while
`SharedLinks.one_by(link_id:)` resolves with `Repo.one` on the bare
column — a cross-phone duplicate would raise
`Ecto.MultipleResultsError`. Downstream consumers (the `connection-
info` key `<link_id>/<type>`, the signaling `shared_link_id`, JWT
`room_id`, the share-URL path segment) all treat `link_id` as an
opaque string. See proposal.md — Why.

## Goals / Non-Goals

**Goals**

- `link_id` is a 22-char nanoid (`A-Za-z0-9_-`, 128-bit entropy) —
  short enough for URLs, well inside every downstream limit.
- The contract `>0, <=22` is enforced at the changeset and global
  uniqueness at the database — the same uniqueness the unscoped
  lookup already assumes.
- Existing rows converge: every stored `link_id` is rewritten to a
  nanoid so no row violates the contract.

**Non-Goals**

- No context/API refactor beyond the link_id contract — duplicated
  `generate/2` clauses, pass-through `else` branches, and
  `remove/2`'s rebuilt scope stay as they are.
- The signaling portal's `shared_link_id_max_length` stays 64 — the
  remote contract is intentionally wider than what we emit.
- No format validation on public lookups — unknown or malformed ids
  resolve as not-found, unchanged.
- No new dependency for id generation.

## Decisions

### Nanoid via `Base.url_encode64(strong_rand_bytes(16), padding: false)`

16 random bytes url-encode to exactly 22 chars using the same
`A-Za-z0-9_-` alphabet as NanoID's default — a "nanoid" in substance
without the package.

- **Chosen**: the codebase's existing token pattern — every other
  random string here (`ssak_`/`aak_` secrets, session tokens) is
  minted as `strong_rand_bytes |> url_encode64(padding: false)`.
  Zero new deps for a one-liner, 128-bit entropy.
- **Rejected**: `nanoid` hex package — same alphabet/entropy, costs a
  dependency; `Ecto.UUID.generate()` — 36 chars with hyphens, the
  shape the previous limit was sized for, now oversized.

### Validation on the two changesets that cast `link_id`

`changeset/3` and `generate_changeset/3` get
`validate_required([:link_id])` (the plain changeset only required
`phone_id` — a linkless `link_id` is meaningless), plus
`validate_length(:link_id, min: 1, max: 22)` and
`unique_constraint(:link_id)`. `rename`/`enable_password`/
`disable_password` changesets don't cast `link_id` — untouched.

### Global unique index, composite dropped

Migration rewrites stored ids first (all unique by construction),
then drops `unique_index [phone_id, link_id]` and the now-redundant
plain `index [link_id]`, and creates `unique_index(:shared_links,
[:link_id])`. Per-phone uniqueness becomes a consequence of global
uniqueness; the scoped `one_by(scope, link_id:)` management lookup is
unaffected.

### Retry on unique violation inside `generate/2`

With 128-bit ids a collision is unmeasurable, but once the constraint
exists the honest failure mode is a regenerated id, not a 500 on a
uniqueness changeset error. `generate/2` retries the mint+insert a
bounded number of times (3) when the insert fails on `:link_id`
uniqueness, then propagates the changeset error. Not exposed as an
option — internal guarantee matching the spec's "generation retries"
clause.

### `generate_link_id/1` → `generate_link_id/0`

The scope argument existed only to salt the sha256; a nanoid needs no
input. Both `generate/2` clauses call the arity-0 generator — scope
is still used for `phone_id` in attrs, unchanged.

### Fixture mirrors production

`generate_shared_link_link_id/0` switches from `Ecto.UUID.generate()`
(36 chars — fails `max: 22`) to the same `strong_rand_bytes(16) |>
url_encode64` one-liner, so every test that inserts through the
changesets keeps passing and fixtures match real id shape.

### Migration is self-contained

The migration defines its own `nanoid()` (`:crypto` only) and updates
each row via `Repo.update_all` — no calls into app modules, so future
schema drift can't break replaying it. `up/0`/`down/0` rather than
`change/0`: `down` restores the old index shape but cannot restore
rewritten ids (called out in Migration Plan).

## Risks / Trade-offs

- **All previously shared URLs die** — the rewrite gives every link a
  new public id → accepted: dev-stage data, no deployed users.
- **`down` cannot restore old ids** → old values are unrecoverable by
  definition; the migration is treated as one-way for data.
- **O(n) row rewrite inside a migration transaction** → trivial at
  current scale; noted for completeness.
- **Fixture/legacy test ids (UUIDs, 36 chars) become invalid** →
  mitigated by switching the fixture generator; any test hardcoding a
  >22-char id needs updating to the fixture helper.
- **Alphabet contains `-` and `_`** → both are path-segment-safe and
  already used in `ssak_`-style secrets; Phoenix route params and
  downstream keys accept them.

## Migration Plan

1. Rewrite: for each `shared_links` row, `update_all` a fresh nanoid
   into `link_id`.
2. Drop `index(:shared_links, [:phone_id, :link_id])` (unique) and
   `index(:shared_links, [:link_id])`.
3. Create `unique_index(:shared_links, [:link_id])`.
4. Deploy order irrelevant beyond the single migration — code and
   data ship together; rollback restores index shape via `down`, but
   `link_id` values are permanently replaced.

## Open Questions

None — generator shape, length bound, data rewrite, remote-contract
scope, and retry behavior were all settled during exploration.
