# Proposal

## Why

In development (and some deployed) environments the stream server admin
portal behind `STREAM_ADMIN_URL` is served over HTTPS with a self-signed
certificate. The `Req` call that fetches the JWT public key from the
portal then fails TLS verification, so `kid` key resolution — and with
it every authenticated connection — breaks. A configuration-level switch
to tolerate self-signed certificates is needed for these environments.

## What Changes

- Configure `:stream_admin_req_opts` in `config/runtime.exs` with
  `connect_options: [transport_opts: [verify: :verify_none]]` so HTTPS
  requests to `STREAM_ADMIN_URL` accept self-signed certificates.
- The setting applies to both `dev` and `prod` runtime branches; a
  comment documents that it must not stay enabled in a production
  environment.
- No code changes: `StreamAdminAPI` already merges
  `Application.get_env(:stream_server, :stream_admin_req_opts, [])`
  into every `Req.get` call.

## Capabilities

### New Capabilities

### Modified Capabilities

- `connection-auth`: the outbound public-key request to the admin
  portal may be configured to skip TLS certificate verification
  (self-signed certs) for non-production use.

## Impact

- `config/runtime.exs` — new `:stream_admin_req_opts` config entry.
- `StreamServer.StreamAdminAPI` — behavior change only through config;
  the module is untouched. TLS verification is disabled for every
  request through it (currently only the public-key fetch).
- `.env.example` / `README.md` — document the setting if needed.
