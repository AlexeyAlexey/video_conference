# Tasks

## 1. Portal Key Fetch

- [ ] 1.1 Change `StreamAdminAPI.fetch_public_key/2` to `fetch_public_key/1`, sending only `public_key_id` in the query params; verify `stream_admin_key_test.exs` asserts `application_id` is absent and `public_key_id` matches
- [ ] 1.2 Change `StreamAdminKey.fetch/2` to `fetch/1` delegating to `fetch_public_key/1`; verify `dotenv -e .env.test mix test test/lib/stream_server/auth/stream_admin_key_test.exs` is green

## 2. Auth Pipeline

- [ ] 2.1 Simplify `AuthUserConnection.extract_kid/1` to accept any binary `kid` as the key id (no split); reject missing/non-binary kids with `"kid is missing or malformed"`; verify the malformed-kid test is replaced by a `kid` verbatim-use test and no portal call happens on a missing kid
- [ ] 2.2 Add `select_application_id/1` requiring a binary `application_id` claim (reject otherwise), update `get_public_key` to `fetch/1`, and return `%{room_id: <claim>, application_id: <claim>, participant_id: _, stream_type: _, custom_params: _}`; verify `auth_user_connection_test.exs` covers: valid token with bare `kid` + `application_id` claim → `{:ok, _}` with raw `room_id` and `application_id`, missing `application_id` → reject, missing `kid` → reject, wrong signature → reject, second same-`kid` token served from cache, ES256 via portal-declared algorithm

## 3. Session State

- [ ] 3.1 Match `application_id` in `ConnectionHandler.handle_session/1` and build `state` with `room_id: application_id <> "/" <> room_id` plus the `application_id` field; verify `connection_handler_test.exs` asserts the namespaced `room_id` and the `application_id` attribute
- [ ] 3.2 Add `:application_id` to the `Map.take` list in `StreamHandler.handle_stream/3`; verify stream state retains `application_id` (assertion in `connection_handler_test.exs` or stream-handler-level check)

## 4. Docs & Full Suite

- [ ] 4.1 Update `AGENTS.md` auth flow: `kid` is a bare key id, portal request sends only `public_key_id`, `application_id` is a required claim, namespacing happens in `ConnectionHandler` state; verify no stale `application_id/key_id` references remain (`rg "application_id/key_id"`)
- [ ] 4.2 Run `dotenv -e .env.test mix test` and verify the full suite is green

## Workflow follow-up

- Archive the change after the project's review requirements are satisfied.
