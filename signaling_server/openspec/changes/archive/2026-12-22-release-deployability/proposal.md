# Proposal

## Why

The signaling server cannot be deployed: it has no release build path (no
`Dockerfile.deb12`, no `rel/` overlays, `mix release` never exercised), its
endpoint serves plain HTTP while the backend's admin portal hands browsers a
`wss://<host>/socket` URI, and its public-key fetch to the admin portal cannot
verify the portal's self-signed certificate because `signaling_admin_req_opts`
is read but never configured. The Ansible deploy change in `deploys/` depends
on all of these.

## What Changes

- Add `Dockerfile.deb12` producing an OTP release under `/app` in a
  `debian:bookworm-slim` runner image, matching the sibling apps' build
  (`elixir:1.19.5-erlang-28.4.2-debian-bookworm-slim` builder). No asset
  pipeline — the app has no `assets.deploy` alias or esbuild/tailwind deps.
- Add `https:` configuration to the prod endpoint in `config/runtime.exs`,
  reading `SSL_KEY_PATH`/`SSL_CERT_PATH` (the shared media cert pushed by
  Ansible), binding the configured `PORT`. The plain `http:` listener is
  replaced — nothing besides `/socket` and LiveDashboard (dev-only) is served.
- Wire `signaling_admin_req_opts` in `config/runtime.exs` so `Req` can reach
  the admin portal over its self-signed TLS at all — default verification
  rejects self-signed peers, so the public-key fetch runs unverified
  (`verify: :verify_none`). The endpoint is unauthenticated by design.
- Ensure the `/socket` websocket transport accepts cross-origin browser
  connections — the browser's `Origin` is the frontend origin, not this
  server's.
- **BREAKING**: prod runtime requires `SSL_KEY_PATH` and `SSL_CERT_PATH` to
  boot (same contract class as `DATABASE_PATH`/`SECRET_KEY_BASE`).

## Capabilities

### New Capabilities

- `production-serving`: The app boots as an OTP release in production — serves
  `/socket` over TLS on the configured port with the media certificate,
  verifies the admin portal's TLS with a configured CA cert when fetching
  public keys, auto-migrates its SQLite database on boot, and fails fast on a
  missing required env var.

## Impact

- `config/runtime.exs` — `https:` endpoint config, `signaling_admin_req_opts`,
  new required env vars.
- `lib/signaling_server_web/endpoint.ex` — socket `check_origin` if needed.
- `Dockerfile.deb12` (new), possibly `rel/overlays/` if a helper script is
  wanted (none strictly required: `PHX_SERVER=true` comes from the env file
  and `Ecto.Migrator` auto-runs on release boot).
- Deployment contract with `deploys/`: env file must supply `PHX_SERVER`,
  `PHX_HOST`, `PORT`, `DATABASE_PATH`, `SECRET_KEY_BASE`,
  `SIGNALING_ADMIN_URL`, `SIGNALING_SERVER_HOST`, `SSL_KEY_PATH`, and
  `SSL_CERT_PATH`.
