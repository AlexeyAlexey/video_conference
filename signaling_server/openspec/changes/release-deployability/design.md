# Design

## Context

See proposal.md — Why. Deploy-side assumptions this design is written
against (from `deploys/provision`): the 12-day self-signed media cert at
`/etc/ssl/certs/server.crt` + `/etc/ssl/private/server.key` is pushed by
the certs role, its SANs include an `IP:` entry for every slot's `host`,
the app user is `signaling_server` with writable `/var/lib/signaling_server`,
and releases run via `switch_release.sh` which sources
`/etc/signaling_server/signaling_server.env` and restarts the unit.

## Goals / Non-Goals

- Goals: TLS-terminated `/socket` in-app; verified admin-portal fetches;
  a Docker-built release tarball; a complete prod env contract.
- Non-goals: no `bin/migrate`/`bin/server` overlay scripts, no admin
  credential (`sigak_`) plumbing — the public-key endpoint is
  unauthenticated; no HTTP listener, no LiveDashboard in prod, no nginx
  in front of this app.

## Decisions

### In-app TLS termination on `PORT`, replacing the `http:` listener

`runtime.exs` gains `https: [ip, port, cipher_suite: :strong, keyfile:
System.get_env("SSL_KEY_PATH"), certfile: System.get_env("SSL_CERT_PATH")]`
and drops `http:`. Alternative considered: nginx fronting on the frontend
host — rejected (user decision): it couples signaling availability to the
frontend box and diverges from stream_server's posture. `SSL_*` names match
stream_server's env contract so the deploy role is uniform.

### Admin-portal fetch runs unverified (`verify_none`)

`signaling_admin_req_opts` is set in prod runtime to `connect_options:
[transport_opts: [verify: :verify_none]]`. Verified `verify_peer`
against the self-signed media cert was ruled out: OTP 26+ reports a
self-signed peer as `{:bad_cert, :selfsigned_peer}` even when the exact
cert is in `cacerts`/`cacertfile` (confirmed empirically against both
`openssl s_server` and `:ssl.listen`) — it can only be accepted via a
`verify_fun` pinning the peer cert, which the user opted not to carry.
The endpoint is unauthenticated anyway; join security rests on the JWT
signature checks, so TLS to the portal adds no auth boundary. Trade-off
accepted: an on-path attacker could substitute public keys and then mint
valid join tokens — acceptable while admin portal and this service sit on
the same trusted segment.

### `check_origin` relaxed for `/socket` only

The browser's `Origin` is the frontend origin (`https://<host>:8443`) while
the endpoint authority is `<host>:4001` — a port mismatch. Origin is not a
security boundary here: join authorization is the JWT in the channel
payload, not the socket handshake. Set `check_origin: false` on the
`/socket` transport rather than maintaining an origin allowlist env.

### `Dockerfile.deb12` mirrors `backend/Dockerfile.deb12`, minus assets

Same `elixir:1.19.5-erlang-28.4.2-debian-bookworm-slim` →
`debian:bookworm-slim` two-stage build, `mix release` into
`_build/prod/rel/signaling_server`. No `mix assets.setup`/`assets.deploy`
and no Node/Rust toolchain — the app ships no asset pipeline. `CMD
["bin/signaling_server", "start"]`.

### No `rel/` overlays

`PHX_SERVER=true` arrives via the deploy env file (systemd runs
`bin/signaling_server start` directly), and `Ecto.Migrator` already runs on
release boot (`skip_migrations?` is false when `RELEASE_NAME` is set), so
no `bin/server`/`bin/migrate` wrappers are needed. `mix release` works
without `rel/`.

## Risks / Trade-offs

- `check_origin: false` widens who can handshake → accepted: every channel
  join is still JWT-gated; `/live` (dev-only) is untouched.
- 12-day cert rotation requires a `signaling_server` restart, like
  stream_server → documented in the deploys runbook; the env file paths
  stay stable so the unit just restarts.
- `SIGNALING_SERVER_HOST` must equal the admin-portal record byte-for-byte
  (incl. `:4001`) → deploy change renders it from inventory `host` +
  `host_port`; flagged as an ops coupling, not code.
- `SIGNALING_ADMIN_URL` may be `http://` or `https://` — TLS to the portal
  is not verified either way (see Decisions), so URL form is unconstrained.

## Migration Plan

1. Land this repo change (Dockerfile + runtime config).
2. Build a release via `gen_release.sh` once available; deploy-side
   provisioning lands separately in `deploys/`.
3. Rollback: switch the `current` symlink to the previous release dir —
   standard `switch_release.sh` path.

## Open Questions

None — blocking decisions are resolved.
