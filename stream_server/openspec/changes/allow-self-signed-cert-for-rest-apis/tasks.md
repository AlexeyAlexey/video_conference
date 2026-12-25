# Tasks

## 1. Configuration

- [x] 1.1 In `config/runtime.exs`, after the `dev`/`prod` `if/else` `end`, add `config :stream_server, :stream_admin_req_opts, connect_options: [transport_opts: [verify: :verify_none]]` with a comment stating that self-signed certificates are accepted for `STREAM_ADMIN_URL` requests and that the setting must NOT be enabled in a production env. Verify `mix compile` succeeds.
- [x] 1.2 Boot the app (`dotenv -e .env iex -S mix`) with `STREAM_ADMIN_URL` pointing at an HTTPS endpoint with a self-signed certificate and verify the public-key fetch succeeds (connection auth no longer fails on TLS verification). If no such endpoint is handy, at minimum verify the app boots and `Application.get_env(:stream_server, :stream_admin_req_opts)` returns the configured opts.

## 2. Documentation

- [x] 2.1 Document the setting in `README.md` and/or `AGENTS.md` (env/config section), including the "not for production" warning; verify the documented snippet matches `config/runtime.exs`.
