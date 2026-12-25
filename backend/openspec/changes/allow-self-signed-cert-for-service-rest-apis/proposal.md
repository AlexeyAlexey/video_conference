# Proposal

## Why

Outbound REST calls from the admin portal to remote stream/signaling
services (`StreamService.RestAPI`, `SignalingServices.RestAPI`) fail TLS
verification when the remote service presents a self-signed certificate.
Deployments in this project mint self-signed certs (see README
"Certificates"), so the calls must be able to connect to them.

## What Changes

- Add `:stream_service_rest_api` and `:signaling_service_rest_api` app-env
  config to `config/dev.exs` and `config/prod.exs` setting
  `connect_options: [transport_opts: [verify: :verify_none]]`, which the
  existing `Keyword.merge` seam in both `RestAPI` modules already forwards
  into `Req`.
- Add a warning comment above each block: TLS verification is disabled —
  do not use this config for a real production environment.

No code changes. `verify_none` is a temporary posture for self-signed lab
deployments; pinning the service cert (`cacertfile`/`cacerts`) is the
intended hardening path later.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

None — no spec-level behavior change. This is deployment TLS posture in
config, not observable API behavior, so `.openspec.yaml` sets
`skip_specs: true`.

## Impact

- `config/dev.exs`, `config/prod.exs` — two config blocks each.
- Affects every outbound call to registered app hosts in dev and prod:
  `X-API-Key` secrets are still encrypted in transit but the peer is no
  longer authenticated (MITM-able). Accepted for now; the warning comment
  marks it as not for real production.
