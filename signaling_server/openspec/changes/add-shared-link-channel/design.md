# Design

## Context

Fresh Phoenix 1.8 skeleton: `SharedLinkConferenceChannel` is untouched generated code (`authorized?/1` returns `true`), and `UserSocket` is not mounted in the endpoint — real clients cannot reach channels at all today. The sibling `video_conference` backend is the JWT issuer: it signs with `Joken` (RS256 default, PEM keys, `kid = "app_id/key_id"`). Backend convention for env files is the `dotenv -e .env mix ...` CLI wrapper; `.env.test` commits throwaway keys (`TELEPHONE_SWITCHBOARD_PRIVET_KEY` precedent).

See proposal.md — Why.

## Goals / Non-Goals

**Goals:**
- JWT-authorized join on `shared_link_conference:<link_id>` with the roster in the join reply.
- A per-conference `ChannelState` GenServer owning participant list + state (`name`, `audio_muted`, `video_muted`), monitored memberships, reliable `participant_left`.
- Thin channel module; logic lives in the `SignalingServer.SharedLink` context (testable without channel plumbing).

**Non-Goals:**
- Minting the JWT — issuer work belongs to the `video_conference` backend (expected: a `signaling_token` field on the `conference_credentials` response).
- Key rotation / `kid` lookup (JWKS) — single static `JWT_PUBLIC_KEY`.
- `participant_name` verification — it is client-supplied (join params and pushes), not a JWT claim.
- Multi-node distribution — the Registry-based lookup is local-node; the server deploys single-host.

## Decisions

### D1: `ChannelState` GenServer per conference — not `Phoenix.Presence`, not replicated assigns

The roster must be readable synchronously during `join/3` (the reply carries it). Pure socket-assigns replication cannot answer that; `Phoenix.Presence` could, but the user chose explicit ownership: one `ChannelState` process per `shared_link_id` holds `%Participant{id, name, audio_muted, video_muted}` and monitor refs. Discovered via `{:via, Registry, {SignalingServer.SharedLink.Registry, link_id}}`, started lazily under `SignalingServer.SharedLink.ChannelStateSupervisor` (DynamicSupervisor).

Alternatives considered: `Phoenix.Presence` (rejected — user wants state modeled explicitly in the channel domain); replicated per-channel rosters (rejected — no synchronous join-time snapshot; contradicts the reply contract).

### D2: `participant_left` is emitted by `ChannelState`, driven by `Process.monitor`

On join the room monitors the channel pid. `:DOWN` → remove → `Phoenix.PubSub.broadcast` `participant_left` to the topic. This catches every exit reason — the backend `RoomChannel`'s `terminate({:shutdown, :local_closed}, ...)` pattern silently leaks on crashes. Channels just translate topic broadcasts into client pushes.

### D3: Roster keyed by `participant_id` with monitor-ref refcounting

The issuer assigns `participant_id` per credentials call, but a client may reuse one JWT in two tabs. Map `participant_id => {participant, [monitor_ref, ...]}`: a repeat join refreshes the entry; `participant_left` fires only when the last connection for that id dies. Alternative (reject duplicate joins) was passed over — reconnecting clients shouldn't be locked out.

### D4: Channel is a thin protocol adapter

`join/3`: `SharedLink.Token.verify(jwt, link_id)` → `ChannelState.join` → `{:ok, %{participants: roster}, socket}`. Optional join params mapped in `Participant` — `participant_name` (string), `audio_muted` and `video_muted` (booleans), extensible — seed the participant's roster state on first join; a present param of the wrong type rejects the join. `participant_name` is capped at 150 characters (`Participant.name_valid?/1`) — enforced at join and on `set_name`, which replies `{:error, :invalid_name}` without updating or broadcasting. `handle_in` for `participant_name_updated` / mute events: forward to `ChannelState`, which updates the roster and broadcasts; channels `push` to their client only when `payload.participant_id != socket.assigns.participant_id` (no self-echo). Idle room (empty roster) terminates.

### D5: Joken, RS256 pinned, public key from `JWT_PUBLIC_KEY`

`SharedLink.Token` builds `Joken.Signer.create("RS256", %{"pem" => pem})` and `verify_and_validate` with a token config requiring `exp` (present + unexpired), `topic_prefix` equal to `"shared_link_conference:"`, `participant_id` (integer), and `shared_link_id` (validated against the topic afterwards). The algorithm is pinned — never taken from the token's `alg` header. Same library (`{:joken, "~> 2.7"}`) and key format the backend issuer uses.

### D6: Config via `runtime.exs` + `dotenv -e` convention; committed test key pair

`config :signaling_server, jwt_public_key: System.get_env("JWT_PUBLIC_KEY")` in `runtime.exs` (all envs; missing → key is nil → verification fails closed). Dev/test provide it via `dotenv -e .env` / `dotenv -e .env.test` like the backend. `.env.test` commits a throwaway RSA pair: public half as `JWT_PUBLIC_KEY`, private half used only by a `test/support` helper that mints tokens with arbitrary claims/expiry.

## Risks / Trade-offs

- [No issuer mints `shared_link_id` JWTs yet] → the verifier lands dormant; contract documented for the backend counterpart change; end-to-end testing needs that field.
- [Single static key; issuer keys rotate] → restart required on rotation; acceptable for now, `kid`-aware JWKS lookup is the documented upgrade path.
- [Unverified `participant_name`] → a client can claim any name (join params and pushes are client-controlled); acceptable — display-only, same trust level as mute flags.
- [Join reply vs live broadcasts race] → a participant joining between the roster snapshot and the `participant_joined` broadcast could be missed or double-reported; clients should dedupe by `participant_id`.
- [Registry is node-local] → fine for single-host; multi-node would need Presence or a distributed tracker.

## Migration Plan

New feature; no data migration. Deploy = set `JWT_PUBLIC_KEY` (public half of the backend's enabled stream-service signing key) and start. Rollback = revert the change; the backend can ship its issuer side independently since nothing calls it until clients use the field.
