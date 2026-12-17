# Proposal

## Why

Shared-link conference credentials mint the signaling join JWT locally
from `SIGNALING_SERVER_URL` / `SIGNALING_SERVER_PRIVATE_KEY` env config.
That bypasses the signaling server admin portal, which already owns the
`POST /signaling-server-admin/api/application/shared-link-connection-credentials`
endpoint — the endpoint that rendezvous-selects a signaling server,
builds the topic, and signs the join token with a managed signing key.
Routing shared-link signaling credentials through that endpoint removes
the duplicated minting logic, drops the env-managed private key, and
makes signaling resolution consistent with how stream servers are
already resolved.

## What Changes

- Add `VideoConference.AdminPortal.SignalingServices.RestAPI`, a REST
  client for the remote signaling service application API —
  `{host}/signaling-server-admin/api/application/*` with the `saak_`
  secret in `X-API-Key` — mirroring `StreamService.RestAPI`, including
  the `:signaling_service_rest_api` env merge for test stubs.
- Rewrite `VideoConference.Signaling.SharedLink.ConnectionCredentials`
  to resolve `SignalingServices.self_credential("shared_link_conference")`,
  POST `country_code`, `shared_link_id`, and `participant_id` to the
  remote endpoint, and adapt the `%{uri, topic, token}` response into
  the existing `signaling_server_opts` response envelope.
- `Signaling.SharedLink.connection_credentials/1` gains a required
  `country_code:` input; the shared-link credentials flow passes the
  shared link's stored country — the same country already used for
  stream server resolution.
- A remote 422 (no signaling server in the resolved country) surfaces
  as an error detail the same way stream `connection-info` 422s do;
  missing self app/key and transport failures surface as
  `:service_unavailable`.
- **BREAKING**: the `topic` in `signaling_server_opts` changes from
  `shared_link_conference:<link_id>` to
  `shared_link_conference:<application_id>/<link_id>`, and the join JWT
  is signed by the portal's enabled signing key (claims per the remote
  endpoint), not by `SIGNALING_SERVER_PRIVATE_KEY`. Deployments must
  register the self signaling service app — host plus `saak_` key —
  via the admin portal before credentials can be issued.
- Remove the now-dead local minting: `VideoConference.Signaling.AuthToken`
  and its test, the `:video_conference, :signaling_server` config and
  the `SIGNALING_SERVER_URL` / `SIGNALING_SERVER_PRIVATE_KEY` env vars,
  and `Signaling.AuthTokenTestHelper`.

## Capabilities

### New Capabilities

### Modified Capabilities

- `conference-credentials`: the three signaling requirements change —
  `signaling_server_opts` is now populated from the remote
  shared-link-connection-credentials call on the `self` signaling
  service app (new resolution requirement), the join token is the
  portal-issued JWT with that endpoint's claim set (modified), and the
  environment-based signaling configuration requirement is removed.

## Impact

- **New code**: `lib/video_conference/admin_portal/signaling_services/rest_api.ex`;
  `self_app_fixture` and remote-stub helpers in
  `test/support/fixtures/signaling_services_fixtures.ex`.
- **Changed code**: `lib/video_conference/signaling/shared_link/connection_credentials.ex`,
  `lib/video_conference/signaling/shared_link.ex` (signature),
  `lib/video_conference/telephone_switchboard/shared_links/connection_credentials.ex`
  (passes `link_country(shared_link)`).
- **Removed code**: `lib/video_conference/signaling/auth_token.ex`,
  `test/lib/video_conference/signaling/auth_token_test.exs`,
  `test/support/signaling_auth_token_test_helper.ex`, the
  `:signaling_server` config in `config/runtime.exs`, and the
  `SIGNALING_SERVER_URL` / `SIGNALING_SERVER_PRIVATE_KEY` entries in
  `.env` and `.env.test`.
- **Tests rewritten**: `signaling/shared_link/connection_credentials_test.exs`
  around a stubbed remote; the telephone-switchboard shared-links tests
  and `shared_link_public_controller_test.exs` stub the remote call
  instead of `stub_signaling_config` / `verify_token`.
- **Ops**: the deployment must have an enabled `shared_link_conference`
  signaling service app marked `self` with an enabled `saak_` key, and
  the signaling server must trust the portal signing key that issues
  join tokens. No mix task — admin UI registration is sufficient.
- **Unchanged**: the remote endpoint itself (already covered by the
  `application-connection-credentials` spec), the
  `signaling_server_opts` envelope shape the frontend consumes, and
  the `:signaling_server_keys` / `:signaling_server_admin_portal`
  configs.
