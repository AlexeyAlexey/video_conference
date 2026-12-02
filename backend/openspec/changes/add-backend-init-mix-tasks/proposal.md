# Proposal

## Why

Initializing a fresh deployment is a ~8-step manual procedure across two admin
portals (see `../README.md`, "Initializing a fresh deployment"): create an
application, mint an `aak_` key, register the stream server, assign the
application, mint an `ssak_` key, register the public key, then mirror the
application + key + signing key in the admin portal. UUIDs and one-time secrets
must be copied between two web UIs in the right order — slow and error-prone.

## What Changes

- New mix task `mix init.stream_server_admin.application` — creates an enabled
  portal application and an enabled `aak_` API key; prints the application UUID
  and the `aak_` secret (shown once) as inputs for the next task.
- New mix task `mix init.admin.stream_service` — given `--app-id` and
  `--api-key` from the previous task, registers the admin-portal
  `StreamServiceApp` (same UUID, `--host` default `http://localhost:4000`),
  marks it `self` and enabled, stores the `aak_` secret as its enabled API key
  (encrypted), and generates a signing key (created disabled, no `key_id`).
- New mix task `mix init.stream_server_admin.stream_server` — registers a
  stream server (`--host` default `localhost:4443`, `--country` default `us`,
  optional `--cert-hash`), assigns the application to it, mints an `ssak_` API
  key; prints the stream server id and the `ssak_` secret (the value for
  `ssak_key` / `STREAM_ADMIN_API_KEY`).
- New mix task `mix init.admin.signing_key` — repoints the self app's host when
  `--host` (default `http://localhost:4000`) differs, publishes the app's
  unpublished signing key to the portal's public-keys API (stores `key_id`),
  then enables it. Requires the backend endpoint to be running and reachable at
  that host; the first three tasks are pure DB writes.

## Capabilities

### New Capabilities

- `backend-initialization`: automated, task-driven bootstrap of the
  stream-server-admin portal and admin portal state (application, API keys,
  stream server registration + assignment, self app, signing key publish +
  enable) so a fresh deployment can authenticate stream servers and sign JWTs
  without manual portal UI steps.

### Modified Capabilities

- (none)

## Impact

- **New code**: `lib/mix/tasks/` — four `Mix.Task` modules orchestrating
  existing context functions; no new dependencies.
- **Reused contexts**: `StreamServerAdminPortal.Applications`
  (`create_application`, `create_api_key`), `StreamServerAdminPortal.StreamServers`
  (`create_stream_server`, `assign_application`, `create_stream_server_api_key`),
  `AdminPortal.StreamService` (`create_app`, `mark_app_self`, `enable_app`,
  `create_api_key`, `generate_signing_key`, `edit_app_host`,
  `publish_signing_key`, `enable_signing_key`).
- **Environment**: tasks run via `dotenv -e .env` like the rest of the project
  (needs `DATABASE_PATH`, `STREAM_SERVER_ADMIN_DATABASE_PATH`,
  `SECRET_KEY_TO_ENCRYPT_PRIVATE_KEY`); `init.admin.signing_key` additionally
  needs the endpoint reachable (the `RestAPI` remote-sync calls do real HTTP).
- **Docs**: `../README.md` initialization section and `backend/README.md`
  should reference the tasks instead of the manual steps.
