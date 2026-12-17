# Design

## Context

`Signaling.SharedLink.ConnectionCredentials` currently mints the join
JWT locally — `signaling_url()` reads `config :video_conference,
:signaling_server` (`SIGNALING_SERVER_URL` /
`SIGNALING_SERVER_PRIVATE_KEY`) and `join_token/2` signs with
`Signaling.AuthToken`. The remote equivalent already exists:
`POST /signaling-server-admin/api/application/shared-link-connection-credentials`
(`saak_`-authenticated) returns `%{uri, topic, token, country_code}`.
The local registry half also already exists:
`AdminPortal.SignalingServices.self_credential("shared_link_conference")`
returns `{:ok, host, decrypted_saak_secret}`. The stream side sets the
precedent this design mirrors end to end —
`AdminPortal.StreamService.RestAPI` plus
`TelephoneSwitchboard.SharedLinks.ConnectionCredentials` calling it
through `self_credential()`.

## Goals / Non-Goals

**Goals:**

- One RestAPI client module for the signaling service application API,
  shaped exactly like `StreamService.RestAPI` (same response mapping,
  same env-merge test hook).
- `Signaling.SharedLink.ConnectionCredentials` becomes a thin
  credential-resolve → remote-call → adapt pipeline, keeping the
  `signaling_server_opts` envelope the caller and frontend consume.
- The shared link's resolved country flows into the remote request.
- Dead local-minting code and env config removed in the same change.

**Non-Goals:**

- No changes to the remote endpoint, its controller, or the
  `application-connection-credentials` capability.
- No bootstrap mix task — the self signaling app is registered through
  the existing admin UI.
- No `phone_call` channel support — the `self` flag and
  `self_credential/1` are already per-channel, so a future
  `phone_call` credentials call needs no plumbing changes.
- No frontend changes: `signaling_server_opts` keeps its shape; the
  topic string stays opaque to the client.

## Decisions

### New module `AdminPortal.SignalingServices.RestAPI`

Lives at `lib/video_conference/admin_portal/signaling_services/rest_api.ex`,
inside the existing `SignalingServices` scope — the same home the
`StreamService` registry gives its client. `@base_path` is
`"/signaling-server-admin/api/application"`. One public function:

```elixir
shared_link_connection_credentials(host, api_key, %{
  country_code: ..., shared_link_id: ..., participant_id: ...})
```

Alternative considered: adding the function to
`StreamService.RestAPI` — rejected; the two clients authenticate
against different portals (`aak_` vs `saak_`) and different base paths,
and the codebase already treats them as separate services.

### Test seam mirrors `:stream_service_rest_api`

`request/2` merges `Application.get_env(:video_conference,
:signaling_service_rest_api)` into the `Req` options so tests stub the
remote with a `plug:`. `SignalingServicesFixtures` gains
`self_app_fixture` (enabled `shared_link_conference` app + `saak_` key
+ `self`) and `stub_remote`/`stub_shared_link_credentials` modeled on
`StreamServiceFixtures.stub_remote`/`stub_connection_info`, including
the `{:remote_request, detail}` report so tests can assert method,
path, `x-api-key`, and body.

### Facade signature gains `country_code:`

`Signaling.SharedLink.connection_credentials(link_id:,
participant_id:, country_code:)` — required, no default. The caller
`TelephoneSwitchboard.SharedLinks.ConnectionCredentials` passes
`link_country(shared_link)` (`"any"` when unset) — the same value it
already sends per stream key, keeping media and signaling resolution
on one country source. Alternative considered: always sending `"any"`
— rejected; it would let signaling land in a different country's pool
than media.

### Response adaptation stays in the credentials module

The endpoint returns a flat `%{uri, topic, token, country_code}`; the
module wraps `uri`/`topic`/`token` into
`%{"signaling_server_opts" => %{...}}` (string keys, as today). The
`country_code` echo is dropped — the caller already knows it. String
keys are kept because the map is merged into the JSON response body
unchanged.

### Error mapping

- `{:error, 422, body}` → `{:error, remote_error_detail(body)}` — the
  same detail pass-through `connection_info` uses; the fallback
  controller renders binary errors as 422.
- `self_credential` errors and every other remote/transport failure →
  `{:error, :service_unavailable}` with an error log (503 surface).
- `{:ok, body}` missing `uri`/`topic`/`token` keys → log +
  `:service_unavailable` (fail closed like a malformed connection-info
  entry).

### Cleanup in the same change

`Signaling.AuthToken` loses its only caller, so it and
`auth_token_test.exs` are deleted, along with
`signaling_auth_token_test_helper.ex` (its `stub_signaling_config` /
`verify_token` users are rewritten to stub the remote). The
`:signaling_server` config block in `runtime.exs` and the two env vars
in `.env`/`.env.test` are removed. `:signaling_server_keys` (portal
signing-key encryption) and `:signaling_server_admin_portal` stay.

## Risks / Trade-offs

- **Deployment ordering** → the portal signing key must be trusted by
  the signaling server (`JWT_PUBLIC_KEY` on that side) and a `self`
  `shared_link_conference` app must exist before this deploys;
  otherwise every credentials request 503s. Mitigation: the error
  surface is identical to today's missing-config failure, and the
  setup is two admin-UI steps.
- **Topic format changes** (`shared_link_conference:<app_id>/<link_id>`)
  → anything pattern-matching the old `<link_id>`-only topic breaks.
  The frontend treats the topic as opaque and the JWT carries both
  parts explicitly, so the risk is confined to out-of-band consumers
  (logs, debugging).
- **Single point of latency** → the credentials request now blocks on
  a second remote call (after `connection-info`). `retry: false` is
  kept, matching the stream client; failure surfaces as 503 rather
  than silently degrading.
