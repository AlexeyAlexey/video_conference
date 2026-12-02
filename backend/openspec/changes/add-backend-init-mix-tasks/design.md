# Design

## Context

Fresh deployments need eight coordinated records across two separate SQLite
databases (`StreamServerAdminPortal.Repo` and the main `Repo`) — see
proposal.md "Why" and `../README.md`. Every record maps to an existing context
function; nothing new needs to be invented in the domain layer. The only
non-DB step is the signing-key publish/enable, which deliberately goes through
`AdminPortal.StreamService.RestAPI` (real HTTP) so the remote public-key record
is created via the same authenticated API an admin would use.

## Goals / Non-Goals

**Goals:**

- Four composable tasks; each task's stdout carries exactly the values the next
  task needs (`--app-id`, `--api-key`, `ssak_` secret, `key_id`).
- No business logic in tasks — thin `OptionParser` + context-call + `Mix.shell().info` wrappers.
- Task 4 exercises the real publish path (`publish_signing_key` +
  `enable_signing_key`), including its remote-consistency checks.

**Non-Goals:**

- Configuring the `stream_server` app itself (`ssak_key` file, TLS certs) —
  the task prints the secret; the operator saves it.
- Idempotent re-runs / adopting the seeded "Default App" — each run creates
  new records (see Risks).
- Setting `cert_hash` automatically — optional `--cert-hash` flag only.

## Decisions

### 1. Task split mirrors the two repos, not the README steps

```
init.stream_server_admin.application  -> Applications.create_application
                                         + Applications.create_api_key
init.admin.stream_service             -> StreamService.create_app(id=app_id,
                                         host) + mark_app_self + enable_app
                                         + create_api_key + generate_signing_key
init.stream_server_admin.stream_server -> StreamServers.create_stream_server
                                         + assign_application
                                         + create_stream_server_api_key
init.admin.signing_key                -> edit_app_host (iff --host differs)
                                         + publish_signing_key
                                         + enable_signing_key
```

Task names carry the scope they write to (`init.stream_server_admin.*` /
`init.admin.*`), matching how the portals are organized. Alternative
considered — one `init.backend` task doing everything — rejected: the user
wants chained single-scope tasks, and splitting keeps the ssak-minting step
independent of the admin-portal steps.

### 2. `--host` lives on task 4, applied via `edit_app_host`

`publish_signing_key` reads the app's *stored* `host` — it takes no host
argument. Task 4 therefore accepts `--host` (default `http://localhost:4000`)
and calls `edit_app_host` when it differs from the stored value before
publishing. Task 2 stores the same default at creation, so the common path is
a no-op. Alternative — pass host through every task — rejected: host is a
property of the app record, not of each step.

### 3. Task 4 does real HTTP, not the test plug hook

`RestAPI` honors a `stream_service_rest_api` `plug:` override (used by tests
to stub the remote in-process). Setting `plug: fn conn -> Endpoint.call(...) end`
would let task 4 run without a live server. Rejected for now: init is a
deploy-time procedure where the endpoint is expected to be up, and real HTTP
also validates that the route + `ApiKeyAuth` wiring works end to end. The
plug path remains a documented fallback if offline init is ever needed.

### 4. Signing key selection in task 4

The task operates on the `self` app's signing key. If exactly one unpublished
(`key_id` nil, not deleted) key exists it is used; zero → error telling the
operator to run task 2 (or generate one); more than one → error listing ids,
with an optional `--key-id` flag to disambiguate. An already-published key
yields `{:error, :already_published}` from the context, surfaced as a clear
failure.

### 5. Output format: `--output-format plain|json`

Every task accepts `--output-format` (default `plain`) because a bash script
drives the chain, not just a human.

- `plain` — labeled lines plus a short "next" hint:
  ```
  application_id: 429d3bc6-...
  api_key:        aak_<uuid>_<random>
  Next: mix init.admin.stream_service --app-id <id> --api-key <key>
  ```
- `json` — a single JSON object on stdout, machine-parseable:
  `{"application_id":"...","api_key":"aak_..."}`,
  `{"stream_server_id":"...","api_key":"ssak_..."}`,
  `{"key_id":"..."}`. No hints or extra lines, so the script can pipe
  straight into `jq`.

Errors go to stderr and exit non-zero in both formats — they never appear in
the JSON payload. Alternative — JSON only — rejected: `plain` stays the
default since humans also run these interactively.

## Risks / Trade-offs

- **Task 4 fails when the endpoint is down** → task prints the precondition up
  front ("requires `mix phx.server` reachable at <host>") and surfaces
  `RestAPI`'s `{:error, exception}` clearly.
- **Re-runs create duplicates** (application names aren't unique; stream
  server `host` is unique → rerun with same host fails the unique constraint)
  → documented: tasks are run-once bootstrap; no delete/merge logic added.
- **Secrets printed to stdout** → same "shown once" contract the portals
  already use; each task warns the secret won't be shown again.
- **Missing `SECRET_KEY_TO_ENCRYPT_PRIVATE_KEY`** → `KeyEncryption` raises on
  task 2's writes; tasks run via `dotenv -e .env` like the rest of the
  project, so the failure path matches existing dev workflow.
- **Seeded "Default App" + dead `ssak_<b64>` key** in fresh DBs (its 2-part
  secret can't satisfy `ApiKeyAuth`'s 3-part parse) → out of scope; the tasks
  mint fresh keys and ignore the seeded row.

## Migration Plan

Additive only — new `lib/mix/tasks/*.ex` files, no schema or config changes.
Docs: update `../README.md` "Initializing a fresh deployment" and
`backend/README.md` to use the tasks. Rollback: delete the task files; any
records they created can be disabled via the existing portal UI.

## Open Questions

(none)
