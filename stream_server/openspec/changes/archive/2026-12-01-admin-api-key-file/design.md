# Design

## Context

See proposal.md — Why. `StreamAdminAPI.api_key/0` previously called
`System.fetch_env!("STREAM_ADMIN_API_KEY")` per request, which is
correct but frozen for the life of the OS process. The portal already
permits several enabled `ssak_` keys per stream server, so overlap
rotation works server-side; the gap was delivering the new secret to a
running node.

## Goals / Non-Goals

**Goals:**
- Rotate the `ssak_` secret without restarting the node.
- Keep the env-var deployment fully working (backwards compatible).
- Never degrade a running server when the key file is mid-write,
  missing, or empty.
- Fail loudly at boot on a misconfigured source.

**Non-Goals:**
- Dynamic `STREAM_ADMIN_URL` — it is config, not a rotated secret.
- Portal-side key issuance (already supported).
- Shared stores (etcd/Redis) — deliberately rejected in discussion; a
  file is enough and adds no infrastructure.

## Decisions

- **Dedicated GenServer (`StreamServer.Auth.AdminApiKey`) instead of
  reading the file inside `StreamAdminAPI`.** Isolates the refresh
  lifecycle, keeps the HTTP client thin, and makes the source
  injectable in tests. Alternative considered: re-read the file on
  every `api_key/0` call — rejected because a non-atomic write could
  return a truncated secret with no last-good fallback.

- **`persistent_term` for the current value.** `get/1` is a
  constant-time read from any process; the GenServer is never on the
  request path. Alternative: ETS like `PublicKeyCache` — unnecessary
  for a single value.

- **Resolve the source once at `init`, not per read.** Environment
  variables are fixed at boot anyway; `STREAM_ADMIN_API_KEY_FILE`
  winning over `STREAM_ADMIN_API_KEY` is a boot-time decision. A
  missing or empty file at boot raises in `init` — the supervisor
  fails, matching `System.fetch_env!/1`'s loud-missing-config
  semantics.

- **Periodic refresh via the GenServer timeout (10s), not lazy
  TTL-on-read.** Refresh work happens once per interval regardless of
  traffic; failures are logged once and the previous value is kept.
  The interval is an `opts` override (`:refresh_interval`) so tests
  can shrink it.

- **`:source` and `:scope` opts for tests.** `start_link(name: nil,
  source: {:file, path}, scope: some_atom)` runs an isolated instance
  writing to `{__MODULE__, scope}` in `persistent_term`, so tests
  never clobber the application singleton.

## Risks / Trade-offs

- Non-atomic file rewrite reads a truncated key → mitigated by the
  refresh keeping the previous value on empty/failed reads, and by the
  portal's key overlap: the old `ssak_` stays valid while the new one
  propagates. Ops should still write `tmp + mv` — documented in
  README.
- Secret now lives in a second file on the host → same exposure class
  as `EnvironmentFile`; documented as the rotation trade-off.
