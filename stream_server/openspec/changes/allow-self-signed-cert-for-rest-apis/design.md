# Design

## Context

`StreamServer.StreamAdminAPI.get/2` merges
`Application.get_env(:stream_server, :stream_admin_req_opts, [])` into
every `Req.get` call (the env is already used by tests to inject a
`Req.Test` plug). `config/runtime.exs` holds all runtime config and is
env-var driven; it has two branches keyed on `MIX_ENV == "dev"`. In
dev, `STREAM_ADMIN_URL` is typically `http://localhost:4000` (plain
HTTP — the option is a no-op); the setting matters wherever the portal
is served over HTTPS with a self-signed certificate.

## Goals / Non-Goals

**Goals:**
- Let HTTPS requests to `STREAM_ADMIN_URL` accept self-signed
  certificates via a single config entry — no code changes.
- Make the "not for production" intent visible at the config site.

**Non-Goals:**
- No runtime code changes (the `req_opts` escape hatch already exists).
- No support for pinning a specific certificate / custom CA — full
  verification bypass only.
- No env-var gating in this iteration.

## Decisions

- **Use the existing `:stream_admin_req_opts` escape hatch.** Req
  accepts `connect_options: [transport_opts: [verify: :verify_none]]`,
  which is forwarded through Finch/Mint to `:ssl` and disables peer
  verification. Alternative (a code path inside `StreamAdminAPI`)
  rejected: the application env was designed for exactly this and
  keeps the HTTP layer untouched.
- **Always-on single block after the dev/prod `if/else`.** The user
  wants the setting in both envs; `runtime.exs` evaluates the whole
  file per boot, so one `config` call after the `end` covers dev and
  prod without duplicating it inside each branch.
- **Warning comment instead of an env-var gate.** An env-gated
  variant (`STREAM_ADMIN_ALLOW_SELF_SIGNED_CERT`) was considered and
  dropped per user request — they want a plain config entry. The
  comment "You should NOT enable this in a production env" carries
  the warning instead.

## Risks / Trade-offs

- [`verify_none` active in production] → the comment warns, but
  nothing enforces; acceptable because the deployment knowingly ships
  the flag (e.g. internal portal cert). If hard enforcement is ever
  wanted, gate on an env var in a follow-up change.
- [Verification disabled for all `StreamAdminAPI` requests] → today
  only the public-key fetch goes through it; blast radius is one
  public, unauthenticated endpoint.

## Migration Plan

None — pure config addition; rollback is deleting the block.

## Open Questions

None.
