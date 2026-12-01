# Tasks

## 1. AdminApiKey worker

- [x] 1.1 Create `StreamServer.Auth.AdminApiKey`: source resolved in
  `init` (`STREAM_ADMIN_API_KEY_FILE` → `{:file, path}`, else
  `{:env, "STREAM_ADMIN_API_KEY"}`), initial value read into
  `:persistent_term`, file sources refreshed via the GenServer timeout
  (`refresh_interval` opt, 10s default); verify `mix compile
  --warnings-as-errors` is clean
- [x] 1.2 Keep-last-good on refresh: failed or whitespace-only file
  reads log a warning and retain the previous key; missing/empty file
  at boot raises in `init`

## 2. Wiring

- [x] 2.1 Add `StreamServer.Auth.AdminApiKey` to
  `StreamServer.Application` children before `Wtransport.Supervisor`
- [x] 2.2 `StreamAdminAPI.api_key/0` delegates to `AdminApiKey.get()`;
  verify existing `stream_admin_key_test.exs` still sees
  `x-api-key: ssak_test_key`

## 3. Tests

- [x] 3.1 `admin_api_key_test.exs`: env source, file source (trimmed),
  rotation picked up on refresh, unreadable/empty file keeps previous
  key, `init` raises on missing and empty file — `dotenv -e .env.test
  mix test` green (74 tests, 0 failures)

## 4. Docs

- [x] 4.1 `STREAM_ADMIN_API_KEY_FILE` added to `.env.example`,
  `.env.test.example`, `AGENTS.md`; README env table lists the real
  `STREAM_ADMIN_*` vars (stale `JWT_LOCAL_HOST_*` refs removed) and
  the systemd `EnvironmentFile` example shows the file pattern with a
  rotation note
