# SignalingServer

Phoenix WebSocket signaling server for shared-link video conferences. It
authorizes participants via JWT, tracks the participant roster of each
conference, and relays presence and media-state events between participants.

The companion `video_conference` backend mints the join JWTs; this service
verifies them against public keys resolved by the token's `kid` header —
served by the backend's signaling server admin portal and cached locally
(60 s ETS TTL).

## Channel protocol

Connect over WebSocket at `socket /socket` (`SignalingServerWeb.UserSocket`),
then join `shared_link_conference:<application_id>/<shared_link_id>` with a
payload:

```json
{"token": "<jwt>", "participant_name": "Alice", "audio_muted": false, "video_muted": true}
```

**JWT claims** — all verified at join; any failure returns
`%{reason: "unauthorized"}`:

| claim | requirement |
| --- | --- |
| `kid` (header) | selects the portal signing key that verifies the signature |
| `exp` | present, not expired |
| `topic_prefix` | equal to `"shared_link_conference"` |
| `topic_postfix` | equal to `<application_id>/<shared_link_id>` recomposed from the claims below |
| `application_id` | binary |
| `shared_link_id` | binary, equal to the link id in the topic |
| `participant_id` | integer |
| `host` | equal to this server's configured `SIGNALING_SERVER_HOST` |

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
- `SignalingServer.SharedLink.Token` — JWT verification (Joken; the `kid`
  header selects the key — `SignalingServer.Auth.PublicKeyCache` /
  `SignalingAdminKey` resolve it from the admin portal, which also declares
  the algorithm)
- `SignalingServer.SharedLink.ChannelState` — one GenServer per conference
  (lazy, `DynamicSupervisor` + `Registry`), owns the roster and monitor-ref
  refcounting; terminates when the roster empties
- `SignalingServer.SharedLink.Participant` — roster entry struct; maps and
  validates the optional join params

## Setup

```bash
cp .env.example .env            # set SIGNALING_ADMIN_URL + SIGNALING_SERVER_HOST
mix setup
dotenv -e .env mix phx.server   # or iex -S mix phx.server
```

Required at boot in every env:

| Variable | Description |
| --- | --- |
| `SIGNALING_ADMIN_URL` | Base URL of the backend's signaling server admin portal — serves the public keys that verify join JWTs (selected by `kid`; unauthenticated endpoint, TLS not verified) |
| `SIGNALING_SERVER_HOST` | This server's `<host>:<port>` as registered in the portal — join tokens' `host` claim must equal it byte-for-byte |

A prod release additionally requires `PHX_SERVER`, `PHX_HOST`, `PORT`,
`DATABASE_PATH`, `SECRET_KEY_BASE`, `SSL_KEY_PATH`, `SSL_CERT_PATH` — the
endpoint terminates TLS itself (no HTTP listener). `JWT_PRIVATE_KEY` /
`JWT_PUBLIC_KEY` are only needed in `.env.test` for test-support token
minting/stubbing.

## Tests

```bash
cp .env.test.example .env.test  # throwaway RSA pair committed for tests
dotenv -e .env.test mix test
dotenv -e .env.test mix precommit
```

## Deployment

The [`deploys`](../deploys) project automates deployment — the Ansible
`signaling_server` role renders `/etc/signaling_server/signaling_server.env`
(`root:signaling_server 0640`) and installs `signaling_server.service`, which
runs the release as the `signaling_server` user from
`/opt/signaling_server/current/app`:

```bash
cd ../deploys/provision
ansible-playbook -i hosts provision.yml          # app user + FHS dirs
ansible-playbook -i hosts certs.yml              # service cert distribution
ansible-playbook -i hosts signaling_server.yml   # env file + systemd unit
```

Release lifecycle (run from `deploys/`, SSH as `signaling_server@<host>`):

```bash
scripts/gen_release.sh ../signaling_server /tmp/signaling_server/releases
scripts/push_release.sh signaling_server <host-ip> /tmp/signaling_server/releases [timestamp]
scripts/switch_release.sh signaling_server <host-ip> [timestamp]
```

The release ships no `bin/migrate` — the app auto-migrates its SQLite DB
under `/var/lib/signaling_server/` on boot, so a switch only flips
`/opt/signaling_server/current` and restarts the service (authorized by the
app user's polkit rule). The endpoint terminates TLS in-app on TCP
`<host>:4001` — allow inbound TCP 4001 on the host/cloud firewall.

**One-time registration:** in the backend's `/signaling-server-admin` portal
create the signaling server with `host` = `<ip>:4001` — byte-for-byte equal
to the env file's `SIGNALING_SERVER_HOST`, including the `:4001` suffix
(join tokens' `host` claim is checked against it) — and assign the
application to it.

**Browser caveat:** clients connect to `wss://<ip>:4001` directly and the
service cert is self-signed, so users must accept the certificate for that
host:port separately — cert exceptions are scoped per host:port (visiting
`https://<ip>:4001` once and accepting the warning is enough).

See [deploys/README.md](../deploys/README.md) for the full workflow.
