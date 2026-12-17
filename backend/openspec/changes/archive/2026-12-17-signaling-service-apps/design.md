# Design

## Context

The admin portal already mirrors a remote service's applications:
`VideoConference.AdminPortal.StreamService` keeps local `stream_service_apps`
records (admin-typed remote id, name, host, `self`, `enabled`) managed
through `StreamServiceAppsLive`'s modal flow. The remote side for this
change — `SignalingServerAdminPortal.Applications.Application` — already
binds each app to an immutable `channel_name` from
`~w(shared_link_conference phone_call)`. See proposal.md for motivation.

## Goals / Non-Goals

**Goals:**

- A `SignalingServiceApp` registry mirroring `StreamServiceApp`, extended
  with `channel_name` and per-channel `self` uniqueness. Unlike the
  stream mirror, `id` is a free-form unique string, not a UUID.
- A management page cloned from `StreamServiceAppsLive`, extended with a
  channel picker (add form only), an edit-description modal, and 50-char
  truncated descriptions.

**Non-Goals:**

- API keys (`saak_` secrets), signing keys, and a `RestAPI` client —
  future increments of the `signaling-service` capability.
- Any change to the remote signaling server admin portal.
- Wiring this registry into credential issuance — nothing consumes it yet.

## Decisions

- **Plural context namespace** — `VideoConference.AdminPortal.SignalingServices`
  in `lib/video_conference/admin_portal/signaling_services/`, matching the
  signaling portal's own convention (`applications/`, `signaling_servers/`)
  rather than the singular `stream_service/` folder. Schema stays
  `SignalingServiceApp` on table `signaling_service_apps`.
- **Plural web namespace** — `live/signaling_services/apps_live.ex`
  defines `VideoConferenceWeb.AdminPortal.SignalingServices.AppsLive`,
  matching the domain namespace; URL stays `/admin/signaling-service/apps`.
- **`channel_name` immutable** — cast only in the create changeset
  (`validate_inclusion` against a `channel_names/0` module attribute);
  no edit changeset touches it. Mirrors the remote rule.
- **Per-channel `self`** — partial unique index on `channel_name WHERE
  self` plus a `unique_self` changeset check scoped to the app's own
  channel (same shape as `StreamServiceApp.unique_self/1`, keyed by
  `channel_name`). Race-safe at the DB level, friendly error up front.
- **`enabled` defaults false** — apps are created disabled, like the
  stream mirror, not like remote signaling apps (default true). The add
  form has no enabled checkbox; activation is a deliberate second step.
- **No `description` uniqueness, no name uniqueness** — diverging from
  the stream mirror (unique name, no description) to match remote
  signaling app semantics: only `id` and the self-per-channel index are
  unique.
- **Own helpers module** — `VideoConferenceWeb.AdminPortal.
  SignalingServicesHelpers` with `channel_name_options/0` and
  `channel_name_label/1`, duplicating the tiny
  `ApplicationHelpers` surface instead of cross-portal reuse: portals
  evolve independently.
- **Dropdown via `DropdownComponent`** — the add form's channel picker
  uses the shared live component (`handle_info({:channel_name_picked,
  _})` → `put_change`), never a native `<select>` (detached popup bug on
  mobile/responsive Chrome).
- **Mirror routes** — the inner admin router gets both
  `live "/signaling-service/apps"` and `live "/admin/signaling-service/apps"`:
  the `/admin`-prefixed mirror exists solely for LiveView `route_info`
  resolution through the `forward "/admin"` mount (documented caveat —
  without it LV mounts are rejected and the page reload-loops).

## Risks / Trade-offs

- [Registry without consumers — apps can be managed but nothing calls
  the remote API yet] → Accepted; this is the deliberately minimal first
  increment. The API-keys/RestAPI change follows the same pattern.
- [Self uniqueness enforced at changeset *and* index level can race] →
  The partial unique index is the authority; the changeset check exists
  only for a friendly error message.
- [`admin-portal` nav spec lists sidebar items literally, so every new
  group requires a delta] → Accepted; this change carries that delta.
