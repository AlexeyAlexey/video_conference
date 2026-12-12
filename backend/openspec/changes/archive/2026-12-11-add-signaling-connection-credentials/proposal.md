# Proposal

## Why

The sibling `signaling_server` now serves a JWT-authorized `shared_link_conference:<link_id>` channel (presence roster, `participant_joined`/`participant_left`, name/mute relay — see `signaling_server/openspec/changes/add-shared-link-channel`), but no issuer mints the required join JWT. The conference credentials response must carry `signaling_server_opts` (uri/topic/token) so clients can connect to the signaling channel and manage participant events.

## What Changes

- **New `VideoConference.Signaling` context** with:
  - `Signaling.SharedLink` — facade exposing `connection_credentials(link_id:, participant_id:)`.
  - `Signaling.SharedLink.ConnectionCredentials` — mints the join JWT and returns `{:ok, %{"signaling_server_opts" => %{"uri" => uri, "topic" => topic, "token" => jwt}}}` where `uri` is `#{SIGNALING_SERVER_URL}/websocket` and `topic` is `shared_link_conference:<link_id>`.
  - `Signaling.AuthToken` — Joken RS256 signer built from the `SIGNALING_SERVER_PRIVATE_KEY` env PEM (`\n`-escaped PEM normalized like the verifier side).
- JWT claims: `topic_prefix: "shared_link_conference:"`, `shared_link_id: <link_id>`, `participant_id: <integer>` (the same participant_id minted for the stream credentials — no type conversion), `exp` (Joken default TTL).
- `TelephoneSwitchboard.SharedLinks.ConnectionCredentials` gains one pipeline step: after `participant_id` is minted, call `Signaling.SharedLink.connection_credentials/1` and merge `signaling_server_opts` into the credentials map.
- `SharedLinkPublicJSON.conference_credentials` renders the new `signaling_server_opts` field.
- **New env vars** via `runtime.exs` (all envs): `SIGNALING_SERVER_URL` (e.g. `ws://host:port/socket`) and `SIGNALING_SERVER_PRIVATE_KEY` (`\n`-escaped PEM; normalized before use).
- Missing/misconfigured env fails closed with `{:error, :service_unavailable}` (503), matching the existing failure contract.

## Capabilities

### New Capabilities

<!-- none -->

### Modified Capabilities

- `conference-credentials`: the issued credentials now include `signaling_server_opts` — `uri` (`ws://` socket endpoint), `topic` (`shared_link_conference:<link_id>`), and `token` (signaling-server join JWT with `topic_prefix`/`shared_link_id`/integer `participant_id`/`exp`, signed by the `SIGNALING_SERVER_PRIVATE_KEY` env key); missing/misconfigured signaling env fails the request as 503.

## Impact

- **Code**: `lib/video_conference/signaling/{shared_link.ex, shared_link/connection_credentials.ex, auth_token.ex}` (new), `lib/video_conference/telephone_switchboard/shared_links/connection_credentials.ex` (pipeline step), `lib/video_conference_web/controllers/shared_link_public_json.ex` (new field), `config/runtime.exs` (env wiring).
- **Env**: new `SIGNALING_SERVER_URL` (`ws://host:port/socket`) and `SIGNALING_SERVER_PRIVATE_KEY` (escaped PEM). `.env.test` reuses the throwaway pair committed in `signaling_server/.env.test` so backend-minted tokens verify against that repo's `JWT_PUBLIC_KEY`.
- **Cross-repo**: this is the issuer counterpart of `signaling_server/openspec/changes/add-shared-link-channel`. Frontend consumption of the new field is out of scope.
- **Tests**: `AuthToken`-level claim tests, `ConnectionCredentials` pipeline tests (URI shape, integer participant_id claim, 503 on missing config), controller test asserting the new response field.
