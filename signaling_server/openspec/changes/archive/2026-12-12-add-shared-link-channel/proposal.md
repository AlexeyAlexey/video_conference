# Proposal

## Why

Shared-link conferences currently have no authorized signaling channel. The generated `SharedLinkConferenceChannel` scaffold accepts any join (`authorized?/1` always returns `true`) and `UserSocket` is not even mounted on the endpoint, so no real client can connect. Participants need a channel that verifies JWT credentials, tracks who is in a conference, and relays presence/state events between participants.

## What Changes

- **Rename** `SignalingServerWeb.SharedLinkConferenceChannel` to `SignalingServerWeb.SharedLinkChannel` (file `shared_link_conference_channel.ex` -> `shared_link_channel.ex`). The topic stays `shared_link_conference:<shared_link_id>`.
- **New `SignalingServer.SharedLink` context** with:
  - `SharedLink.Token` — verifies the join JWT against the `JWT_PUBLIC_KEY` public key (RS256, PEM), requiring an unexpired `exp` claim, a `topic_prefix` claim equal to `"shared_link_conference:"`, a `shared_link_id` claim matching the topic's link id, and an integer `participant_id` claim.
  - `SharedLink.ChannelState` — a `GenServer` per conference (started lazily under a `DynamicSupervisor`, looked up via a unique `Registry`) that owns the participant roster and each participant's state (`name`, `audio_muted`, `video_muted`). It monitors channel processes; on `:DOWN` it removes the participant and broadcasts `participant_left`.
  - `SharedLink.Participant` — struct describing a roster entry.
- **Join contract**: `join("shared_link_conference:" <> link_id, %{"token" => jwt}, socket)` returns `{:ok, %{participants: [...]}, socket}` with the already-connected roster, or `{:error, %{reason: "unauthorized"}}` on any verification failure. Optional join params (`participant_name`, `audio_muted`, `video_muted`, ...) seed the joiner's roster state.
- **Channel events** — client pushes are rebroadcast to the other participants with the sender's `participant_id` injected: `participant_name_updated {name}`, `audio_muted`, `audio_unmuted`, `video_muted`, `video_unmuted`. Server pushes: `participant_joined` (the new participant's roster entry), `participant_left` (`participant_id`).
- **Mount `socket "/socket", SignalingServerWeb.UserSocket`** in the endpoint so real websocket clients can reach the channel.
- **Configuration**: new `JWT_PUBLIC_KEY` env var loaded via `runtime.exs`; `.env`/`.env.test` convention (dotenv CLI) with a committed throwaway RSA key pair for tests — public half for config, private half for a token-minting test helper.
- **Tests** for `Token` verification, `ChannelState` roster/lifecycle behavior, and all channel join/event paths.

## Capabilities

### New Capabilities

- `shared-link`: JWT-authorized shared-link conference channel — token verification at join, participant roster management, and participant presence/state event relay between conference participants.

### Modified Capabilities

<!-- None — no existing specs. -->

## Impact

- **Code**: `lib/signaling_server_web/channels/{shared_link_conference_channel.ex -> shared_link_channel.ex, user_socket.ex, endpoint.ex}`, `lib/signaling_server/application.ex`, new `lib/signaling_server/shared_link/` modules, `config/runtime.exs`, `config/dev.exs`, `config/test.exs`.
- **Dependencies**: adds `{:joken, "~> 2.7"}` (JWT verification; same library the issuing backend uses).
- **Env**: `JWT_PUBLIC_KEY` required at runtime; `.env` (dev) and `.env.test` (test) follow the backend's `dotenv -e` convention.
- **Cross-repo contract (not in this change)**: the `video_conference` backend must eventually mint JWTs carrying `topic_prefix`, `shared_link_id`, `participant_id` (integer), and `exp` claims signed by its stream-service signing key — presumably as a field on the `conference_credentials` response. This change delivers the verifier side only.
- **Out of scope**: key rotation / multi-key (`kid`) lookup — a single static `JWT_PUBLIC_KEY` is used; `Phoenix.Presence` is intentionally not used in favor of the `ChannelState` GenServer.
