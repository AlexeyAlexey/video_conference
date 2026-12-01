# Proposal

## Why

Rotating `STREAM_ADMIN_API_KEY` requires editing `EnvironmentFile` and
restarting every stream server. The portal already supports multiple
enabled `ssak_` keys per server (overlap rotation); the only manual step
left is delivering the new secret to a running node, which cannot change
its own OS environment.

## What Changes

- New supervised worker resolves the `X-API-Key` secret from
  `STREAM_ADMIN_API_KEY_FILE` — a file re-read on a short interval — when
  set, and from the `STREAM_ADMIN_API_KEY` environment variable
  otherwise. A failed or empty file read keeps the previous key; a
  missing or empty file at boot prevents startup.
- `StreamServer.StreamAdminAPI` sends the resolved secret instead of
  reading `STREAM_ADMIN_API_KEY` itself.
- `.env.example` / `.env.test.example`, `AGENTS.md`, and `README.md`
  document `STREAM_ADMIN_API_KEY_FILE`; the README env table drops the
  retired `JWT_LOCAL_HOST_*` rows.

## Capabilities

### Modified Capabilities

- `connection-auth`: adds a requirement describing how the stream
  server API key presented in `X-API-Key` is sourced and rotated
  without a restart.

## Impact

- New `StreamServer.Auth.AdminApiKey` module, started in the
  supervision tree before `Wtransport.Supervisor`.
- Env contract: new optional `STREAM_ADMIN_API_KEY_FILE`;
  `STREAM_ADMIN_API_KEY` remains the fallback.
- No breaking changes — deployments without the new variable behave
  exactly as before.
