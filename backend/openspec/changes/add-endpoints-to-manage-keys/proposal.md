# Proposal

## Why

Applications can only manage their stream server public keys through the
portal UI today. They need to automate key lifecycle — uploading key
material, enabling/disabling, rotating by removal — from their own
systems using the `aak_` credentials they already hold for the
`/api/application` endpoints.

## What Changes

- Add a `GET /api/application/public-keys` endpoint listing the
  authenticated application's live (non-removed) stream server public
  keys.
- Add six `POST /api/application/public-keys/<op>` endpoints letting an
  `aak_`-authenticated application manage its own keys: `add`, `enable`,
  `disable`, `remove`, `rename`, `change-description`.
- Add an application-scoped key lookup to the `Applications` context so
  a credential can never reach another application's keys.

## Capabilities

### New Capabilities

- `application-stream-server-keys`: Lets an application list and manage
  its own stream server public keys through the stream server admin
  portal API, authenticated by its `aak_` credential and scoped so only
  its own keys are reachable.

### Modified Capabilities

## Impact

- `lib/video_conference_web/stream_server_admin_portal/router.ex` —
  new routes inside the existing `/api/application` scope (no new
  pipeline, no LiveView mirror routes needed — the caveat is
  LiveView-only).
- New controller
  `VideoConferenceWeb.StreamServerAdminPortal.Applications.PublicKeysController`.
- `lib/video_conference/stream_server_admin_portal/applications.ex` —
  one new app-scoped `StreamServerPublicKey` fetch; all six mutations
  already exist with their event semantics.
