# Proposal

## Why

`stream_service_apps` still carries a `deleted_at` column left over from
when apps could be soft-deleted. App removal was dropped in favor of the
`enabled` flag, so the column is dead weight: every app query,
uniqueness check, and partial index still filters on
`deleted_at IS NULL` even though no code path can ever set it. Removing
the column and making `enabled` the single "is this app live" signal
simplifies the model and removes a filter that can only ever be true.

## What Changes

- Drop the `deleted_at` column from `stream_service_apps` and remove the
  `deleted_at` field from the `StreamServiceApp` schema.
- Remove `is_nil(deleted_at)` predicates from app lookups (`list_apps`,
  `get_app!`) — all apps, including disabled ones, remain listed and
  manageable.
- Rebuild the partial unique indexes on `stream_service_apps` without
  the `deleted_at IS NULL` predicate: `name` becomes unique across all
  apps, and `self` stays unique across apps carrying the flag.
- Gate remote credential resolution on `enabled`: resolving an app's
  API-key credential (`enabled_api_key_secret`, used by publish /
  enable / disable / remove remote sync and `self_credential`) requires
  the app to be enabled. A disabled `self` app reports
  `{:error, :no_self_app}`; a disabled app resolves
  `{:error, :no_enabled_api_key}`. `has_enabled_api_key?/1` reflects the
  same rule so UI enable/disable hints stay consistent.
- **BREAKING** (internal): name uniqueness now covers disabled apps — a
  disabled app's name can no longer be reused (previously only
  soft-deleted rows freed a name; those can no longer exist).
- Remove the `soft_delete_app` test fixture and rewrite deleted-app test
  cases in terms of the `enabled` flag.
- API key and signing key soft delete is unchanged — those tables keep
  `deleted_at`.

## Capabilities

### New Capabilities

### Modified Capabilities

- `stream-service`: app records lose the `deleted_at` field; name
  uniqueness and the single-`self` rule apply across all apps (not just
  non-deleted); remote credential resolution requires an enabled app;
  the "reuse a deleted app's name" scenario is replaced.

## Impact

- **Migration**: one migration dropping `deleted_at` and rebuilding the
  `stream_service_apps_name_index` and
  `stream_service_apps_one_self_index` unique indexes without the
  `deleted_at` predicate (SQLite requires dropping the indexes before
  the column they reference).
- **Code**: `StreamServiceApp` schema/changeset helpers and
  `StreamService` context queries in
  `lib/video_conference/admin_portal/stream_service/`.
- **Tests**: `stream_service_fixtures.ex` (`soft_delete_app` removed),
  `stream_service_test.exs`, and the three admin-portal LiveView tests
  that reference soft-deleted apps.
- **No external/API impact**: `deleted_at` was never exposed; key
  soft-delete behavior is untouched.
