# Tasks

## 1. Production runtime config

- [x] 1.1 In `config/runtime.exs` prod block, replace the `http:` endpoint listener with `https:` bound to `PORT` on `::`, `cipher_suite: :strong`, `keyfile`/`certfile` read from `SSL_KEY_PATH`/`SSL_CERT_PATH` via the existing required-env pattern. Verify: `MIX_ENV=prod mix compile` succeeds and boot fails fast when either SSL var is unset.
- [x] 1.2 In `config/runtime.exs` prod block, set `config :signaling_server, :signaling_admin_req_opts` to `connect_options: [transport_opts: [verify: :verify_none]]` so the public-key fetch works against the portal's self-signed cert — Mint/Req's default `verify_peer` cannot accept a self-signed peer without pinning machinery. Verify: `SignalingAdminAPI.fetch_public_key/1` succeeds against an HTTPS endpoint serving the self-signed media cert.
- [x] 1.3 In `lib/signaling_server_web/endpoint.ex`, relax `check_origin` on the `/socket` websocket transport so foreign origins (the frontend) are accepted. Verify: a socket/channel test connects with an `Origin` header that does not match the endpoint.
- [x] 1.4 Update `.env.example` — add `PHX_SERVER`, `PORT`, `DATABASE_PATH`, `SECRET_KEY_BASE`, `SSL_KEY_PATH`, `SSL_CERT_PATH`; remove or fix the stale `sigak_` comment. Verify: the documented set is sufficient to boot prod.
- [x] 1.5 Update `AGENTS.md` env-var section to match the new contract. Verify: required-at-boot list matches `runtime.exs`.

## 2. Release packaging

- [x] 2.1 Add `Dockerfile.deb12` modeled on `backend/Dockerfile.deb12` — same builder/runner images, `mix deps.get`/`deps.compile`/`compile`/`release`, no asset steps, `CMD ["bin/signaling_server", "start"]`. Verify: `docker build -f Dockerfile.deb12 -t signaling_server .` completes.
- [x] 2.2 Verify the release artifact: extract `/app` from the built image and run `bin/signaling_server start` with the full prod env set — confirm it listens TLS on `PORT` and `Ecto.Migrator` has applied migrations to `DATABASE_PATH`.

## 3. Integration verification

- [x] 3.1 Smoke-test a `wss://<host>:<PORT>/socket/websocket` connect trusting the media cert with a foreign `Origin` — the upgrade succeeds.
- [x] 3.2 Run `dotenv -e .env.test mix precommit` — clean.

## Workflow follow-up

- Land this change, then run the `deploys/` provisioning change (`signaling-server-serving` spec: env file, systemd unit, certs role, playbook).
