# Design

## Context

`stream_service_apps.deleted_at` is vestigial: app removal was already
dropped and the column can never be set, yet `is_nil(a.deleted_at)`
still appears in `StreamService.list_apps/1`, `get_app!/1`,
`enabled_api_key_secret/2` (both variants), the `unique_name` and
`unique_self` changeset helpers, and two partial unique indexes
(`stream_service_apps_name_index`, `stream_service_apps_one_self_index`).
API key and signing key tables keep real soft-delete and are untouched.
See proposal.md — Why.

## Goals / Non-Goals

**Goals:**

- One migration that drops `deleted_at` and rebuilds both indexes
  without the `deleted_at` predicate.
- `enabled` becomes the only "is this app live" signal: it gates remote
  credential resolution everywhere a remote call is made on an app's
  behalf.
- Admin management paths (list, get, rename, host edit, `self` toggle,
  `enabled` toggle) keep working on all apps, including disabled ones.

**Non-Goals:**

- No behavior change to API key / signing key soft delete.
- No new error atom for the disabled-app case — existing
  `:no_enabled_api_key` / `:no_self_app` atoms are reused.
- No UI redesign; the existing `enabled` checkbox and "No enabled API
  key" publish hint already express the semantics.

## Decisions

### Enabled gates credential resolution; reads stay unfiltered

Every `is_nil(a.deleted_at)` on apps is removed, but only the
credential-resolution queries gain `a.enabled == true` instead:

- `list_apps/1`, `get_app!/1` — drop the predicate with no replacement.
  Disabled apps must stay visible and fetchable or they could never be
  re-enabled, renamed, or unmarked `self`. The `not_deleted/1` helper
  becomes unused and is deleted (key queries already inline their
  `is_nil(k.deleted_at)`).
- `enabled_api_key_secret/1` (app-driven join) — `is_nil(a.deleted_at)`
  becomes `a.enabled == true`. A disabled app resolves
  `{:error, :no_enabled_api_key}`, aborting publish, remote
  enable/disable/remove, and `key_id` checks before any remote call.
- `enabled_api_key_secret/2` (self variant) — `a.self == true` gains
  `a.enabled == true`; a disabled self app resolves
  `{:error, :no_self_app}` rather than a new atom. The app is "not a
  usable self app", which is what the caller needs to know; the
  alternative (a distinct `:self_app_disabled` error) adds a third
  error case every caller must handle for no actionable difference.
- `has_enabled_api_key?/1` — joins the app and adds `a.enabled ==
  true`, so the LiveView's "No enabled API key" publish hint matches
  what credential resolution would do. Alternative: leave it
  app-agnostic — rejected because the button would look enabled and
  then fail with a confusing error.

### Name and `self` uniqueness become unqualified

With no deleted rows possible, the partial predicates lose their
purpose:

- `unique_name` — `unsafe_validate_unique(:name, Repo)` without the
  `is_nil(deleted_at)` query; the index becomes a plain unique index on
  `name`. A disabled app's name stays taken — this is intended
  (**BREAKING** vs. the old deleted-name-reuse behavior, but nothing
  could produce a deleted row anyway).
- `unique_self` — drop `is_nil(a.deleted_at)` from the `Repo.exists?`
  check; the index stays partial but narrows to `WHERE self`. A
  disabled app still holds the flag — disabling does not clear `self`,
  keeping flag management explicit.

### Index-first migration order

SQLite cannot drop a column referenced by an index (the partial `WHERE
deleted_at IS NULL` clauses). The migration therefore:

1. Drops `stream_service_apps_name_index` and
   `stream_service_apps_one_self_index`.
2. `ALTER TABLE stream_service_apps DROP COLUMN deleted_at`.
3. Recreates `stream_service_apps_name_index` as a plain unique index
   on `name`, and `stream_service_apps_one_self_index` as a partial
   unique index `WHERE self` (existing name kept).

### Test updates instead of fixture rewrites

`StreamServiceFixtures.soft_delete_app/1` cannot survive the column
drop — it writes the column directly. It is removed; its call sites
become `StreamService.disable_app/1` (or are deleted where the scenario
no longer exists):

- "lists all non-deleted apps" / "returns all non-deleted apps" → list
  all apps including disabled.
- "raises for a deleted app" (`get_app!`) → deleted; a disabled app is
  still returned.
- "reuses a deleted app's name" → "rejects a name taken by a disabled
  app".
- "a soft-deleted self app frees the flag" → inverted: "a disabled self
  app still holds the flag" (marking a second app fails).
- "returns {:error, :no_self_app} when only a deleted app is self" →
  same assertion with `disable_app/1`.
- The app row assertions (`app.deleted_at == nil`) are dropped.
- `has_enabled_api_key?` gains a "false when the app is disabled" case;
  signing-keys LiveView test asserts the publish hint on a disabled
  app.

## Risks / Trade-offs

- [Existing dev databases may hold legacy rows with `deleted_at` set —
  dropping the column destroys that audit trail] → acceptable: the rows
  were already invisible to every query; nothing reads the value.
- [A disabled `self` app surfaces as `:no_self_app`, which callers may
  read as "configure self" rather than "enable self"] → callers
  (`ConnectionCredentials`) already only distinguish success/failure;
  the admin sees the disabled checkbox on the apps page.
- [`enabled` gating changes remote-sync behavior for existing
  deployments that have disabled apps with enabled keys — remote calls
  now fail earlier] → desired: a disabled app should not make remote
  calls; this is the point of the flag.
