# Tasks

## 1. RestAPI public-keys client

- [x] 1.1 Add a `post/4` helper beside `get/4` in `lib/video_conference/admin_portal/stream_service/rest_api.ex` (same `request/2` pipeline and `map_response/1`, JSON body params), and add `add_public_key/3`, `enable_public_key/3`, `disable_public_key/3`, `remove_public_key/3` hitting `/stream-server-admin/api/application/public-keys/{add,enable,disable,remove}`; extend `test/lib/video_conference/admin_portal/stream_service/rest_api_test.exs` with `plug:`-stubbed tests asserting method, path, `x-api-key` header, params, and error-status mapping; verify via `dotenv -e .env.test mix test test/lib/video_conference/admin_portal/stream_service/rest_api_test.exs`

## 2. Context orchestration in `StreamService`

- [x] 2.1 Add enabled-API-key resolution for an app (returns the decrypted secret or a "no enabled API key" error) plus `publish_signing_key/2`-style function: call `RestAPI.add_public_key` with `public_key`, `algorithm`, `enabled`, `name`, and `external_id` = the signing key's id, then store the returned `key_id` via `edit_signing_key_id/2`; remote failure or missing credential returns an error without touching the key; verify with `plug:`-stubbed tests in `test/lib/video_conference/admin_portal/stream_service_test.exs` covering success (key_id stored), retry-idempotency, no-credential, remote failure, and that the request params carry no private key material (`dotenv -e .env.test mix test test/lib/video_conference/admin_portal/stream_service_test.exs`)
- [x] 2.2 Make enable/disable remote-first for published keys: when `key_id` is present call `RestAPI.enable_public_key`/`disable_public_key` before `set_signing_key_enabled`, writing local state only on remote success (404 → error, `key_id`/`enabled` untouched); unpublished keys keep existing local-only behavior; verify with stubbed tests covering success, remote failure, and 404 in `stream_service_test.exs`
- [x] 2.3 Make signing key removal remote-first for published keys: when `key_id` is present call `RestAPI.remove_public_key` first — remote 404 proceeds to local `delete_signing_key/1`, any other failure aborts with an error and keeps the record; unpublished keys delete locally only; verify with stubbed tests covering all branches in `stream_service_test.exs`
- [x] 2.4 Support unpublishing through key-id clearing or repointing: a context path that, for a repoint, first syncs the new `key_id` remotely (`enable`/`disable` matching the key's `enabled` flag — a failure aborts with the old `key_id` untouched), then calls `RestAPI.remove_public_key` on the old `key_id` and stores the submitted value (blank or new id) only on remote success (404 proceeds, other failure aborts and keeps the old `key_id`); blank→non-blank edits keep calling `edit_signing_key_id/2` with no remote call (both superseded by 5.3); verify stubbed tests covering all branches in `stream_service_test.exs`

## 3. Signing keys LiveView

- [x] 3.1 Add a per-row actions menu to `lib/video_conference_web/admin_portal/live/stream_service_signing_keys_live.ex` using the popover pattern from `stream_server_public_keys_live.ex` (`hero-ellipsis-vertical` + `popovertarget`), offering "Publish" and "Remove"; move the existing Remove button into the menu and assign whether the selected app has an enabled API key (for the Publish disabled state); verify the menu renders both items via `test/video_conference_web/admin_portal/live/stream_service_signing_keys_live_test.exs`
- [x] 3.2 Wire "Publish" to the context publish function: on success store `key_id` and refresh the row with a flash; disable the item with a tooltip — "Key is already published" when `key_id` is set (wins over the other case), "No enabled API key" when the app lacks an enabled credential (put the tooltip on a wrapper element since disabled buttons don't emit mouse events); failure shows an error flash and leaves `key_id` unset; verify LiveView tests with the `plug:` stub covering publish success, already-published tooltip, no-credential tooltip, and remote failure
- [x] 3.3 Route the `toggle-enabled` handler through the remote-first context path so published keys call remote enable/disable first, surfacing remote failures (incl. 404) as error flashes with the checkbox re-rendered to its persisted state; verify LiveView tests for published toggle success and failure
- [x] 3.4 Route `confirm-delete` through the remote-first removal: published keys call remote remove first (404 still deletes locally, other failures abort with an error flash), unpublished keys delete locally as before; verify LiveView tests for each branch
- [x] 3.5 Intercept `save-key-id`: any different `key_id` on a published key (blank or repoint) is rejected with an error flash — a published key's `key_id` is immutable; blank→non-blank saves go through the remote record sync (see 5.3); verify LiveView tests for clear/repoint rejection, unknown-id failure, and set-key-id branches

## 4. Final verification

- [x] 4.1 Run `dotenv -e .env.test mix precommit` and fix any compile warnings, formatting, or test failures

## 5. Remote public-key fetch endpoint and key sync

- [x] 5.1 Add `GET /api/application/public-keys/get` to `PublicKeysController` returning `%{key_id, key, name, description, algorithm, external_id, enabled}` for a live `key_id` (404 for unknown/removed/foreign, 400 for missing/malformed, 401 for non-`aak_` credentials), plus `PublicKeysJSON.get/1`, the router entry, and controller tests
- [x] 5.2 Add `RestAPI.get_public_key/3` (GET with the `key_id` query param) and `plug:`-stubbed tests in `rest_api_test.exs`
- [x] 5.3 Make `set_signing_key_id/2` fetch the new `key_id`'s remote record when the submitted id is set from blank and require the remote public key, `enabled` flag, and `algorithm` to match the local record — a mismatch aborts with `{:remote_mismatch, field, local, remote}` shown to the admin (a 404 or other remote failure aborts and keeps the `key_id` unset); reject any change on a published key, clearing or repointing, with `:already_published` — unpublishing happens only by deleting the key; update context and LiveView tests
- [x] 5.4 Update the spec deltas (the stream-service client scope plus a new `application-stream-server-keys` delta for the `get` endpoint), design.md, and proposal.md; rerun `dotenv -e .env.test mix precommit`
- [x] 5.5 Run the same remote check when registering a new signing key with a non-blank `key_id` (paste or generate): `create_signing_key/1` fetches the remote record for a valid changeset and requires `key`, `enabled`, and `algorithm` to match the submitted values — a mismatch, fetch failure, or missing credential aborts the insert; `save-key` surfaces the error flash and keeps the modal open; fixtures insert published keys directly, bypassing the remote check; update context and LiveView tests
- [x] 5.6 Validate `key_id` is a UUID: `StreamServiceSigningKey.valid_key_id?/1` plus `validate_change` in `changeset`/`key_id_changeset` and the add-modal's schemaless `key_form`; `set_signing_key_id/2` short-circuits a non-UUID submission with `{:error, :invalid_key_id}` before any remote call; update context and LiveView tests
- [x] 5.7 Enforce `(stream_service_app_id, key_id)` uniqueness: partial unique index (`deleted_at IS NULL AND key_id IS NOT NULL`, convention-named for ecto_sqlite3's fabricated constraint names) plus `unique_constraint` in `changeset`/`key_id_changeset`; update context tests

## Workflow follow-up

- Archive the change after the project's review requirements are satisfied.
- Verify the archived result.
