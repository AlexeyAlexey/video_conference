# Proposal

## Why

`SharedLink.link_id` is generated as a 64-character hex string
(`sha256(phone_id <> UUID) |> Base.encode16()`), carries no length
validation anywhere, and is only unique per owning phone — yet public
lookups resolve shared links by `link_id` alone (`Repo.one` on the
unscoped column), so a cross-phone collision would raise
`Ecto.MultipleResultsError` rather than a clean not-found. The id is
also embedded in the public share URL, so it should be short and
URL-safe. The contract becomes: a non-empty string of at most 22
characters, globally unique.

## What Changes

- `link_id` generation switches to a nanoid —
  `Base.url_encode64(:crypto.strong_rand_bytes(16), padding: false)`:
  exactly 22 characters from `A-Za-z0-9_-`, 128-bit entropy, the same
  URL-safe shape the codebase already uses for `ssak_`/`aak_` secrets
  and session tokens. `generate_link_id/1` drops its scope argument —
  the phone id was only hash salt.
- `SharedLink.changeset/3` and `SharedLink.generate_changeset/3` gain
  `validate_length(:link_id, min: 1, max: 22)` and
  `unique_constraint(:link_id)`; generation retries the insert with a
  fresh id on a uniqueness violation.
- **BREAKING (data)**: a migration rewrites every stored `link_id` to
  a fresh nanoid — previously shared link URLs stop resolving (404).
- Index rework: the composite
  `unique_index(:shared_links, [:phone_id, :link_id])` and the plain
  `index(:shared_links, [:link_id])` are replaced by
  `unique_index(:shared_links, [:link_id])` — global uniqueness that
  the unscoped `one_by(link_id:)` lookup already assumes.
- `test/support/fixtures/shared_links_fixtures.ex`
  `generate_shared_link_link_id/0` switches from `Ecto.UUID.generate()`
  (36 chars — would now fail validation) to the same nanoid generator.
- The signaling-server admin portal's `shared_link_id_max_length`
  stays 64 — the remote contract accepts anything non-empty up to 64;
  we simply emit shorter ids.
- Lookup stays format-agnostic: `one_by(link_id:)` returns
  `{:error, :not_found}` for anything that doesn't match, so malformed
  or legacy ids 404 rather than 400.

## Capabilities

### New Capabilities

- `shared-links`: phone-owned shared conference links — the `link_id`
  identity contract (shape, uniqueness, resolution) and the generation
  guarantee that every link carries a fresh, globally unique id.

### Modified Capabilities

None — `conference-credentials` behavior is unchanged: the public
endpoint still resolves links by `link_id` and returns 404 for unknown
ids; no requirement text changes.

## Impact

- `lib/video_conference/telephone_switchboard/shared_links.ex` —
  `generate_link_id/1` → `generate_link_id/0` returning a nanoid;
  `generate/2` retries on unique violation.
- `lib/video_conference/telephone_switchboard/shared_links/shared_link.ex`
  — length + unique-constraint validations on the two changesets that
  cast `link_id`.
- New migration under `priv/repo/migrations/` — rewrite `link_id`
  values, swap the two existing indexes for a global unique index.
- `test/support/fixtures/shared_links_fixtures.ex` — fixture mints
  nanoids matching production shape.
- Downstream headroom improves: the stream `connection-info` key
  (`<link_id>/<type>`) shrinks from 70 to at most 28 chars (limit 64),
  and the signaling `shared_link_id` drops from exactly-64 to 22.
- All previously issued shared-link URLs stop working — accepted:
  dev-stage data, no deployment carries users yet.
- No API shape, controller, channel, or frontend changes — `link_id`
  remains an opaque path segment everywhere it is consumed.
