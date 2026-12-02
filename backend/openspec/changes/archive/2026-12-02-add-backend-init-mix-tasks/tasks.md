# Tasks

## 1. `init.stream_server_admin.application` task

- [x] 1.1 Create `lib/mix/tasks/init.stream_server_admin.application.ex` — `Mix.Task` that calls `StreamServerAdminPortal.Applications.create_application` (enabled, `--name` option with a sensible default) and `create_api_key`, then prints `application_id:` and `api_key:` (the `aak_` plaintext) plus the next-task hint. Honors `--output-format plain|json` (default `plain`; `json` emits `{"application_id","api_key"}`). Verify: `dotenv -e .env mix init.stream_server_admin.application` creates an enabled app + enabled `aak_` key and prints both values.
- [x] 1.2 Add a test (e.g. `test/mix/tasks/init_stream_server_admin_application_test.exs`) driving the task via `Mix.Task.run` and asserting the plain and json outputs and DB records. Verify: `dotenv -e .env.test mix test` passes.

## 2. `init.admin.stream_service` task

- [x] 2.1 Create `lib/mix/tasks/init.admin.stream_service.ex` — `--app-id`, `--api-key` (required), `--host` (default `http://localhost:4000`), `--algorithm` (default `RS256`); calls `StreamService.create_app(id: app_id, host:)` + `mark_app_self` + `enable_app` + `create_api_key` (encrypted `aak_`, enabled) + `generate_signing_key`. Honors `--output-format` (json: `{"app_id","host"}`). Fail cleanly on missing flags. Verify: run against task 1's output produces an enabled `self` app, one enabled decryptable API key, one disabled keyless signing key.
- [x] 2.2 Add a test asserting the three records and the failure on missing flags. Verify: `dotenv -e .env.test mix test` passes.

## 3. `init.stream_server_admin.stream_server` task

- [x] 3.1 Create `lib/mix/tasks/init.stream_server_admin.stream_server.ex` — `--app-id` (required), `--host` (default `localhost:4443`), `--country` (default `us`), `--cert-hash` (optional); calls `StreamServers.create_stream_server` + `assign_application` + `create_stream_server_api_key`, prints `stream_server_id:` and `api_key:` (`ssak_` plaintext) with the `ssak_key`-file hint. Honors `--output-format` (json: `{"stream_server_id","api_key"}`). Verify: run creates the server with defaults, assignment row exists, output carries the `ssak_` secret.
- [x] 3.2 Add a test covering defaults, assignment, printed secret, and failure on an invalid `--country`. Verify: `dotenv -e .env.test mix test` passes.

## 4. `init.admin.signing_key` task

- [x] 4.1 Create `lib/mix/tasks/init.admin.signing_key.ex` — `--host` (default `http://localhost:4000`), optional `--key-id`, honors `--output-format`; resolves the `self` app, calls `edit_app_host` when `--host` differs, selects the unpublished signing key (erroring on zero/ambiguous), then `publish_signing_key` + `enable_signing_key`. Verify: with `dotenv -e .env mix phx.server` running, the task publishes via the real `public-keys/add` API, stores `key_id`, and enables both records; a second run fails `already_published`.
- [x] 4.2 Add a test using the `stream_service_rest_api` `plug:` hook (as in `stream_service_test.exs`) asserting publish + enable (json output `{"key_id"}`) and the error cases (no unpublished key, remote failure). Verify: `dotenv -e .env.test mix test` passes.

## 5. Docs + end-to-end verification

- [x] 5.1 Update `../README.md` "Initializing a fresh deployment" and `backend/README.md` to document the four-task sequence and the task-4 server-running precondition. Verify: docs show the chained commands with outputs feeding the next task.
- [x] 5.2 Run the full sequence on a fresh dev DB (`dotenv -e .env mix ecto.reset`, then tasks 1→4 with `phx.server` up for task 4) and verify `self_signing_parameters` + `self_credential` resolve and connection-info returns the registered server. Verify: end-to-end init completes and `StreamService.self_signing_parameters()` returns `{:ok, params}`.
- [x] 5.3 Run `dotenv -e .env.test mix precommit` and fix any issues. Verify: clean exit.
