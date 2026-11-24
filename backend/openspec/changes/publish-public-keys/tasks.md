# Tasks

## 1. RestAPI public-keys client

- [ ] 1.1 Add a `post/4` helper beside `get/4` in `lib/video_conference/admin_portal/stream_service/rest_api.ex` (same `request/2` pipeline and `map_response/1`, JSON body params), and add `add_public_key/3`, `enable_public_key/3`, `disable_public_key/3`, `remove_public_key/3` hitting `/stream-server-admin/api/application/public-keys/{add,enable,disable,remove}`; extend `test/lib/video_conference/admin_portal/stream_service/rest_api_test.exs` with `plug:`-stubbed tests asserting method, path, `x-api-key` header, params, and error-status mapping; verify via `dotenv -e .env.test mix test test/lib/video_conference/admin_portal/stream_service/rest_api_test.exs`

## 2. Context orchestration in `StreamService`

- [ ] 2.1 Add enabled-API-key resolution for an app (returns the decrypted secret or a "no enabled API key" error) plus `publish_signing_key/2`-style function: call `RestAPI.add_public_key` with `public_key`, `algorithm`, `enabled`, `name`, and `external_id` = the signing key's id, then store the returned `key_id` via `edit_signing_key_id/2`; remote failure or missing credential returns an error without touching the key; verify with `plug:`-stubbed tests in `test/lib/video_conference/admin_portal/stream_service_test.exs` covering success (key_id stored), retry-idempotency, no-credential, remote failure, and that the request params carry no private key material (`dotenv -e .env.test mix test test/lib/video_conference/admin_portal/stream_service_test.exs`)
- [ ] 2.2 Make enable/disable remote-first for published keys: when `key_id` is present call `RestAPI.enable_public_key`/`disable_public_key` before `set_signing_key_enabled`, writing local state only on remote success (404 → error, `key_id`/`enabled` untouched); unpublished keys keep existing local-only behavior; verify with stubbed tests covering success, remote failure, and 404 in `stream_service_test.exs`
- [ ] 2.3 Make signing key removal remote-first for published keys: when `key_id` is present call `RestAPI.remove_public_key` first — remote 404 proceeds to local `delete_signing_key/1`, any other failure aborts with an error and keeps the record; unpublished keys delete locally only; verify with stubbed tests covering all branches in `stream_service_test.exs`
- [ ] 2.4 Support unpublishing through key-id clearing or repointing: a context path that, for a repoint, first syncs the new `key_id` remotely (`enable`/`disable` matching the key's `enabled` flag — a failure aborts with the old `key_id` untouched), then calls `RestAPI.remove_public_key` on the old `key_id` and stores the submitted value (blank or new id) only on remote success (404 proceeds, other failure aborts and keeps the old `key_id`); blank→non-blank edits keep calling `edit_signing_key_id/2` with no remote call; verify stubbed tests covering all branches in `stream_service_test.exs`

## 3. Signing keys LiveView

- [ ] 3.1 Add a per-row actions menu to `lib/video_conference_web/admin_portal/live/stream_service_signing_keys_live.ex` using the popover pattern from `stream_server_public_keys_live.ex` (`hero-ellipsis-vertical` + `popovertarget`), offering "Publish" and "Remove"; move the existing Remove button into the menu and assign whether the selected app has an enabled API key (for the Publish disabled state); verify the menu renders both items via `test/video_conference_web/admin_portal/live/stream_service_signing_keys_live_test.exs`
- [ ] 3.2 Wire "Publish" to the context publish function: on success store `key_id` and refresh the row with a flash; disable the item with a tooltip — "Key is already published" when `key_id` is set (wins over the other case), "No enabled API key" when the app lacks an enabled credential (put the tooltip on a wrapper element since disabled buttons don't emit mouse events); failure shows an error flash and leaves `key_id` unset; verify LiveView tests with the `plug:` stub covering publish success, already-published tooltip, no-credential tooltip, and remote failure
- [ ] 3.3 Route the `toggle-enabled` handler through the remote-first context path so published keys call remote enable/disable first, surfacing remote failures (incl. 404) as error flashes with the checkbox re-rendered to its persisted state; verify LiveView tests for published toggle success and failure
- [ ] 3.4 Route `confirm-delete` through the remote-first removal: published keys call remote remove first (404 still deletes locally, other failures abort with an error flash), unpublished keys delete locally as before; verify LiveView tests for each branch
- [ ] 3.5 Intercept `save-key-id` when the key was published and the submitted `key_id` is blank or different: show a confirmation modal with "If you remove key id, key will be unpublished." — confirm runs the context unpublish path (remote remove on the old `key_id`, then store the submitted value), cancel leaves the `key_id` unchanged and no remote call is made; blank→non-blank saves publish the key with no remote call; verify LiveView tests for repoint (including new-id sync failure) and clear confirm/cancel, 404, remote-failure, and set-key-id branches

## 4. Final verification

- [ ] 4.1 Run `dotenv -e .env.test mix precommit` and fix any compile warnings, formatting, or test failures

## Workflow follow-up

- Archive the change after the project's review requirements are satisfied.
- Verify the archived result.
