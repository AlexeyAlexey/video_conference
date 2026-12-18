# Proposal

## Why

The JWT `kid` header currently smuggles two values — `application_id/key_id` — and the stream server trusts the application id before signature verification to namespace PubSub rooms. The token issuer now emits the application id as a verified claim, so the `kid` can carry only the key id, the portal lookup simplifies to a single key id, and the room namespace comes from authenticated claims instead of an unverified header.

## What Changes

- **BREAKING**: The `kid` header is a bare public key id — no `application_id/` prefix, no splitting on `/`. A token without a `kid`, or with a non-binary `kid`, is rejected. Old-format `application_id/key_id` kids are not accepted (coordinated deploy with the token issuer).
- **BREAKING**: The admin portal public-key request drops the `application_id` query parameter — `GET .../public-key?public_key_id=<key_id>`. Key ids are expected to be globally unique across applications on the portal side.
- **BREAKING**: `application_id` becomes a required JWT claim (binary). Tokens without it are rejected.
- The auth result map returns the claim `room_id` unmodified plus a new `application_id` attribute; `application_id <> "/" <> room_id` namespacing moves into `ConnectionHandler` when it builds session state (PubSub topics stay `application_id/room_id`, behavior unchanged downstream).
- `StreamAdminKey.fetch/2` becomes `fetch/1`; `StreamAdminAPI.fetch_public_key/2` becomes `fetch_public_key/1`.
- `application_id` is carried in `ConnectionHandler` and stream state alongside the namespaced `room_id`.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `connection-auth`: `kid` format changes to a bare key id; the portal request drops the `application_id` param; `application_id` becomes a required claim and the source of the room-id namespace; the auth result exposes raw `room_id` plus `application_id`.

## Impact

- **Code**: `lib/stream_server/auth/auth_user_connection.ex`, `lib/stream_server/auth/stream_admin_key.ex`, `lib/stream_server/stream_admin_api.ex`, `lib/stream_server/connection_handler.ex`, `lib/stream_server/stream_handler.ex` (`Map.take` keeps `:application_id`)
- **Specs**: `openspec/specs/connection-auth` — requirements 1, 2, and 5 rewritten
- **Tests**: `auth_user_connection_test.exs`, `stream_admin_key_test.exs`, `connection_handler_test.exs` — claims gain `application_id`, kids become `key-1`-style, room-id assertions unchanged (still namespaced)
- **Docs**: `AGENTS.md` auth-flow section documents `application_id/key_id`
- **External**: token issuer must emit bare `key_id` kids and an `application_id` claim; the portal public-key endpoint must resolve by `public_key_id` alone — both coordinated out of band, no transition period
