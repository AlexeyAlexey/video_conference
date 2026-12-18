# Tasks

## 1. Link id contract in the schema

- [x] 1.1 In `SharedLink.changeset/3` and `SharedLink.generate_changeset/3`, add `validate_required([:link_id])` (plain changeset only — generate already requires it), `validate_length(:link_id, min: 1, max: 22)`, and `unique_constraint(:link_id)`; verify with new `shared_link_test.exs` cases: >22-char and empty/missing `link_id` rejected, and inserting a duplicate `link_id` under a *different* phone returns `{:error, changeset}` with a uniqueness error
- [x] 1.2 Switch `SharedLinksFixtures.generate_shared_link_link_id/0` from `Ecto.UUID.generate()` to `Base.url_encode64(:crypto.strong_rand_bytes(16), padding: false)`; verify fixture-built links still insert cleanly (existing `shared_links_test.exs` stays green)

## 2. Nanoid generation

- [x] 2.1 Replace `generate_link_id/1` with `generate_link_id/0` returning `Base.url_encode64(:crypto.strong_rand_bytes(16), padding: false)`; update both `generate/2` clauses; verify `SharedLinks.generate/2` returns a link whose `link_id` matches `^[A-Za-z0-9_-]{22}$` (new assertion in `shared_links_test.exs`)
- [x] 2.2 Wrap the `Repo.insert` in `generate/2` so a `:link_id` uniqueness violation retries with a fresh id (bounded, 3 attempts, then propagates the changeset error); verify the existing "generates unique link_id for each call" test plus the new collision path stay green

## 3. Migration: rewrite ids, global unique index

- [x] 3.1 Add a migration with `up/0`/`down/0` — `up` rewrites every row's `link_id` to a nanoid via a self-contained `:crypto`-based helper + `Repo.update_all`, drops `index(:shared_links, [:phone_id, :link_id])` and `index(:shared_links, [:link_id])`, creates `unique_index(:shared_links, [:link_id])`; `down` restores the previous index shape (ids stay rewritten); verify `dotenv -e .env mix ecto.migrate` succeeds and a `Repo.all` spot-check shows every stored `link_id` matching `^[A-Za-z0-9_-]{22}$`

## 4. Verification

- [x] 4.1 Run `dotenv -e .env.test mix precommit` and verify compile (warnings-as-errors), format, and the full test suite are green

## Workflow follow-up

- Archive the change after the project's review requirements are satisfied.
