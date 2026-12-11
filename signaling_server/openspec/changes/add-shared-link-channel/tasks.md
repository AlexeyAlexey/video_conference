# Tasks

## 1. Dependencies and configuration

- [x] 1.1 Add `{:joken, "~> 2.7"}` to `mix.exs` and verify `mix deps.get` succeeds
- [x] 1.2 Read `JWT_PUBLIC_KEY` in `config/runtime.exs` into `config :signaling_server, jwt_public_key: ...` for all envs; verify a join verification path can fetch it via `Application.get_env/3`
- [x] 1.3 Fill `.env.example` and `.env.test.example` with `JWT_PUBLIC_KEY` (and a committed throwaway RSA pair: public half for `JWT_PUBLIC_KEY`, private half for the test helper); verify `dotenv -e .env.test mix test` loads it

## 2. `SignalingServer.SharedLink` context

- [x] 2.1 Create `SignalingServer.SharedLink.Token` — `verify(jwt, shared_link_id)`: RS256 signer from configured PEM, `verify_and_validate` requiring `exp` (present, unexpired), `topic_prefix` equal to `"shared_link_conference:"`, `participant_id` (integer), and `shared_link_id` match; verify unit tests cover valid token, wrong link, expired, missing `exp`, missing `participant_id`, wrong-key signature, malformed input, missing key
- [x] 2.2 Create `test/support` token-minting helper using the committed test private key; verify tests can mint tokens with arbitrary claims and `exp`

## 3. `ChannelState` GenServer

- [x] 3.1 Create `SignalingServer.SharedLink.Participant` struct (`id`, `name`, `audio_muted`, `video_muted`); verify it compiles
- [x] 3.2 Create `SignalingServer.SharedLink.ChannelState` GenServer: one per `shared_link_id` via `{:via, Registry, {SignalingServer.SharedLink.Registry, link_id}}`, roster keyed by `participant_id` with monitor-ref refcounting, `join` returns roster, name/mute updates broadcast events to the topic, `:DOWN` removes and broadcasts `participant_left`, terminates when empty; verify GenServer tests cover roster snapshot, refcounted duplicate ids, `:DOWN` removal + broadcast, state updates, idle shutdown
- [x] 3.3 Add `{Registry, keys: :unique, name: SignalingServer.SharedLink.Registry}` and `{DynamicSupervisor, name: SignalingServer.SharedLink.ChannelStateSupervisor}` to `lib/signaling_server/application.ex`; verify the app boots and a room starts lazily on first join

## 4. Channel rename and wiring

- [x] 4.1 Rename `shared_link_conference_channel.ex` -> `shared_link_channel.ex`, module `SignalingServerWeb.SharedLinkConferenceChannel` -> `SignalingServerWeb.SharedLinkChannel`; update `user_socket.ex` mapping (topic stays `shared_link_conference:*`); verify `mix compile` is clean
- [x] 4.2 Implement `join/3`: `Token.verify` -> `ChannelState.join` -> `{:ok, %{participants: roster}, socket}` or `{:error, %{reason: "unauthorized"}}`; optional join params (`participant_name`, `audio_muted`, `video_muted`, mapped in `Participant`) seed the roster state; implement `handle_in` for `participant_name_updated`, `audio_muted`, `audio_unmuted`, `video_muted`, `video_unmuted` (forward to `ChannelState`) and `handle_info` translating broadcasts to client pushes (skip own `participant_id`); verify channel tests cover every unauthorized variant, roster-in-reply, `participant_joined`/`participant_left`, all five rebroadcast events with injected `participant_id` and no self-echo
- [x] 4.3 Rename the test file to `shared_link_channel_test.exs` and rewrite it for the new contract; verify `mix test` passes

## 5. Endpoint and housekeeping

- [x] 5.1 Mount `socket "/socket", SignalingServerWeb.UserSocket` in `lib/signaling_server_web/endpoint.ex`; verify a websocket connect path exists (socket mount appears in endpoint config)
- [x] 5.2 Run `dotenv -e .env.test mix precommit` and fix any warnings/failures

## Workflow follow-up

- Backend counterpart (separate repo): mint `shared_link_id`-claim JWTs — e.g. a `signaling_token` field on the `conference_credentials` response.
- Document `dotenv -e .env` / `.env.test` convention in this repo's `AGENTS.md` when implementation lands.
