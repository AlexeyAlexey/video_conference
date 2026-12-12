# SignalingServer

Phoenix WebSocket signaling server for shared-link video conferences. It
authorizes participants via JWT, tracks the participant roster of each
conference, and relays presence and media-state events between participants.

The companion `video_conference` backend mints the join JWTs (RS256, PEM keys);
this service only verifies them against a configured public key.

## Channel protocol

Connect over WebSocket at `socket /socket` (`SignalingServerWeb.UserSocket`),
then join `shared_link_conference:<shared_link_id>` with a payload:

```json
{"token": "<jwt>", "participant_name": "Alice", "audio_muted": false, "video_muted": true}
```

**JWT claims** — all verified at join; any failure returns
`%{reason: "unauthorized"}`:

| claim | requirement |
| --- | --- |
| `exp` | present, not expired |
| `topic_prefix` | equal to `"shared_link_conference:"` |
| `shared_link_id` | equal to the link id in the topic |
| `participant_id` | integer |

**Optional join params** — seed the joiner's roster state; a present param of
the wrong type rejects the join:

| param | type |
| --- | --- |
| `participant_name` | string, max 150 characters |
| `audio_muted` | boolean |
| `video_muted` | boolean |

A successful join replies `%{participants: [...]}` with the already-connected
roster (each entry: `participant_id`, `participant_name`, `audio_muted`,
`video_muted`); the joiner itself is excluded.

**Client pushes** — rebroadcast to the *other* participants with the sender's
`participant_id` injected (no self-echo):

- `participant_name_updated` `{"name": "..."}` — also updates the roster;
  replies `%{reason: "invalid_name"}` when the name is invalid
- `audio_muted` / `audio_unmuted` / `video_muted` / `video_unmuted`

**Server pushes:**

- `participant_joined` — the new participant's roster entry
- `participant_left` — `%{participant_id}`, fired when a participant's last
  connection ends (one token can be reused across tabs)

## Internals

- `SignalingServerWeb.SharedLinkChannel` — thin protocol adapter
- `SignalingServer.SharedLink.Token` — JWT verification (Joken, RS256 pinned,
  public key from `JWT_PUBLIC_KEY`)
- `SignalingServer.SharedLink.ChannelState` — one GenServer per conference
  (lazy, `DynamicSupervisor` + `Registry`), owns the roster and monitor-ref
  refcounting; terminates when the roster empties
- `SignalingServer.SharedLink.Participant` — roster entry struct; maps and
  validates the optional join params

## Setup

```bash
cp .env.example .env            # set JWT_PUBLIC_KEY (PEM, \n-escaped)
mix setup
dotenv -e .env mix phx.server   # or iex -S mix phx.server
```

## Tests

```bash
cp .env.test.example .env.test  # throwaway RSA pair committed for tests
dotenv -e .env.test mix test
dotenv -e .env.test mix precommit
```
