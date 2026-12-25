# Tasks

## 1. Dev config

- [x] 1.1 In `config/dev.exs`, add a warning comment and the two env-merge blocks: `config :video_conference, :stream_service_rest_api, connect_options: [transport_opts: [verify: :verify_none]]` and `config :video_conference, :signaling_service_rest_api, connect_options: [transport_opts: [verify: :verify_none]]` — comment states TLS verification is disabled and must not be used for a real production env; verify `mix compile` is clean

## 2. Prod config

- [x] 2.1 In `config/prod.exs`, add the identical comment + two blocks as in 1.1 — verify `MIX_ENV=prod mix compile` is clean

## 3. Integration check

- [x] 3.1 Boot the app (`dotenv -e .env iex -S mix phx.server` or `dotenv -e .env mix phx.server`) against a stream/signaling service on `https://` with a self-signed cert and verify `RestAPI.connection_credentials/3` / `shared_link_connection_credentials/3` return `{:ok, _}` instead of a TLS error; verify `dotenv -e .env.test mix test` still passes (test `plug:` stubs unaffected)

## Workflow follow-up

- Revisit hardening later: replace `verify_none` with cert pinning (`cacertfile`/`cacerts`) before real production use.
- Archive the change after review requirements are satisfied.
