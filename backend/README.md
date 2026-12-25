# VideoConference

An experiment in building video conferencing **without WebRTC**, using:

- [WebCodecs](https://developer.mozilla.org/en-US/docs/Web/API/WebCodecs_API) — low-level access to individual video frames and audio chunks, giving full control over how media is processed (e.g. editors, video conferencing).
- [WebTransport](https://developer.mozilla.org/en-US/docs/Web/API/WebTransport_API) — a modern alternative to WebSockets, transmitting data between client and server over HTTP/3.

## Architecture

| Component | Repository / Role |
|-----------|-------------------|
| Backend (this repo) | Phoenix 1.8 API + Channels (phone auth, phone book, shared links, call signaling). SQLite via `ecto_sqlite3`, Bandit HTTP server |
| Stream server | [http3_server](https://github.com/AlexeyAlexey/http3_server) — HTTP/3 (WebTransport) media relay |
| Frontend | [video_conference_vite](https://github.com/AlexeyAlexey/video_conference_vite) — Vite + vanilla JS app using WebCodecs/WebTransport |
| All-in-one setup | [videoconference_docker_compose](https://github.com/AlexeyAlexey/videoconference_docker_compose) — runs all three apps together |

## HTTP/3

HTTP/3 uses the QUIC protocol over UDP to eliminate head-of-line blocking, providing better performance on unstable networks and reducing latency.

It enables reliable transport via streams and unreliable transport via UDP-like datagrams.

The app currently uses streams, but datagrams could be used for video while a stream is better suited for audio. The way data packets are managed needs to be revised to support datagrams.

When a stream is opened and chunks of video are sent through it, the receiving side gets a continuous stream of bytes, so a way to determine where each chunk begins and ends is needed. Look at [video_conference_vite](https://github.com/AlexeyAlexey/video_conference_vite) for an example implementation.

### Datagrams

If we use datagrams, we need to account for ordering and size limitations — each packet cannot exceed a certain maximum size. To work within these constraints, each chunk would be split into smaller parts and reassembled on the receiving side.

## Development setup

### Prerequisites

```bash
sudo apt update
sudo apt install dotenv-cli
```

### Environment variables

Copy `.env.example` to `.env` and `.env.test.example` to `.env.test`, then adjust the values.

| Variable | Description |
|----------|-------------|
| `MIX_ENV` | Mix environment (`dev`/`test`) |
| `PHX_HOST` | Hostname used for URL generation |
| `PHX_SERVER` | Set to `true` to start the server in releases |
| `PORT` | HTTP port (default `4000`) |
| `DATABASE_PATH` | Path to the SQLite database file |
| `STREAM_SERVER_ADMIN_DATABASE_PATH` | Path to the stream server admin portal SQLite database file (separate `StreamServerAdminPortal.Repo`) |
| `SIGNALING_SERVER_ADMIN_DATABASE_PATH` | Path to the signaling server admin portal SQLite database file (separate `SignalingServerAdminPortal.Repo`) |
| `SIGNALING_SERVER_SOCKET_SCHEME` | `ws` / `wss` scheme baked into the `uri` returned by the signaling portal's `shared-link-connection-credentials` API |
| `DEFAULT_STREAM_SERVER_APP_ID` | Optional UUID for the seeded default portal application (read at migration time; unset = random) |
| `DEFAULT_STREAM_SERVER_API_KEY` | Optional secret for the seeded default portal API key (read at migration time; unset = random `ssak_...`) |
| `SECRET_KEY_TO_ENCRYPT_PRIVATE_KEY` | Secret used to encrypt stored stream server private keys (generate with `mix phx.gen.secret`) |
| `SECRET_KEY_BASE` | Phoenix secret (64+ chars, generate with `mix phx.gen.secret`) |
| `JWT_SECRET` | Secret used by Joken for auth tokens |
| `SSL_KEY_PATH` / `SSL_CERT_PATH` | TLS key/cert paths |

### Running

```bash
dotenv -e .env iex -S mix phx.server
```

### Tests

```bash
dotenv -e .env.test mix test
```

### Other useful commands

```bash
mix setup        # install deps, create DB, run migrations, seed, build assets
mix ecto.reset   # drop DB and run ecto.setup
mix precommit    # compile (warnings as errors), format, run tests
```

## Admin portal

A small administrative web UI lives under `/admin`, isolated from the phone-based user authentication but sharing the same database. Admin data is stored in dedicated `admins` / `admin_tokens` tables, created and seeded by regular migrations in `priv/repo/migrations`.

- **Sign in:** `http://localhost:4000/admin/log-in` (controller-rendered page, email + password)
- **Dashboard:** `http://localhost:4000/admin` (LiveView, requires authentication)
- **Settings:** `http://localhost:4000/admin/settings` — change the admin password. A successful change expires **all** admin sessions including the current one, so you'll be redirected back to the sign-in page.
- **Sign out:** the "Log out" button in the navigation bar (a plain form POST with `_method=delete`, works without JavaScript).

**Default credentials:** `admin@admin.com` / `admin`, seeded by migration — change this password immediately on any non-local deployment.

Admin sessions are cookie-based (token stored server-side in `admin_tokens`, valid for 14 days) and are completely independent of the phone-token authentication used by the API and channels.

## Stream server admin portal

A second administrative UI lives under `/stream-server-admin`, forwarded from the main router to `VideoConferenceWeb.StreamServerAdminPortal.Router` (`lib/video_conference_web/stream_server_admin_portal/router.ex`). It manages the registry of stream servers and the third-party applications that integrate with them — applications, application↔server assignments, JWT signing keys, and API keys.

Unlike the `/admin` portal, it uses its **own database**: `VideoConference.StreamServerAdminPortal.Repo` backed by `STREAM_SERVER_ADMIN_DATABASE_PATH`, with migrations in `priv/stream_server_admin_portal_repo/migrations` (run by the usual `mix ecto.migrate`, which covers both repos).

**Browser UI** — email/password auth via `StreamServerAdminPortal.AdminAuth`, cookie sessions (`:stream_server_admin_token`, valid for 14 days, `current_scope.admin`), same default credentials `admin@admin.com` / `admin` seeded by migration — change immediately on any real deployment.

- **Sign in:** `http://localhost:4000/stream-server-admin/log-in`
- **Dashboard:** `http://localhost:4000/stream-server-admin`
- **Settings:** `/stream-server-admin/settings` — change password (expires all sessions)
- **Applications:** `/stream-server-admin/applications` — manage applications and their assigned servers (`/applications/stream-servers`)
- **Signing keys:** `/stream-server-admin/signing-keys` — register or generate JWT signing key pairs; the first enabled key signs join tokens and its record id is the JWT `kid`
- **API keys:** `/stream-server-admin/api-keys` — issue application (`aak_`) credentials
- **Stream servers:** `/stream-server-admin/stream-servers` — manage servers, assign them to applications, and issue stream server (`ssak_`) credentials under `/stream-servers/api-keys`

**JSON API** — authenticated by the `X-API-Key` header via the `ApiKeyAuth` plug, which assigns `conn.assigns.api_credential`. The secret prefix selects the credential type, not the permission: `ssak_` = stream server key (`stream_server_api_keys`), `aak_` = application key (`application_api_keys`). Secrets are shown once at creation; only the bcrypt hash and a lookup prefix are stored. All auth failures return the same `401 {"errors": {"detail": "Unauthorized"}}`. The `GET .../api/public/stream-server/public-key` endpoint is exempt — it serves public key material and needs no credentials (an `X-API-Key` header is ignored).

| Endpoint | Credential | Purpose |
|----------|------------|---------|
| `GET /stream-server-admin/api/public/stream-server/public-key?id=` | none (public) | Fetch an enabled signing key's public material by its record id (the JWT `kid`) |
| `POST /stream-server-admin/api/application/connection-credentials` | `aak_` | Issue connection credentials for `{"keys": [{"key", "country_code", "stream_type"}], "participant_id"}` (1–4 key entries, alpha-2 country codes or `"any"`, `stream_type` of `video`/`audio`/`any`) — each key rendezvous-selects a server from that entry's country pool and returns `{"key", "country_code", "stream_type", "uri", "cert_hash?", "token"}` where `token` is a join JWT signed by the portal's first enabled signing key and `uri` carries it as `?auth_token=` |
| `GET /stream-server-admin/api/application/available-countries` | `aak_` | List `{"country_code": "..."}` entries for country codes that have an assigned stream server |

A default application and API key are seeded by migration — set `DEFAULT_STREAM_SERVER_APP_ID` / `DEFAULT_STREAM_SERVER_API_KEY` before migrating to pin them.

**Event store** — the portal context includes an append-only event store (`StreamServerAdminPortal.EventStore`, `events`/`streams`/`event_listeners` tables). Mutations record domain events on aggregate streams via `Ecto.Multi`; listener processes configured under `config :video_conference, :stream_server_admin_portal` (`event_listeners`, `event_listener_poll_interval`) poll stored events.

**LiveView + `forward` caveat** — same as `/admin`: requests arrive stripped of the `/stream-server-admin` prefix, but LiveView channel mounts verify the public URL, so the router keeps prefixed **mirror `live` routes** solely for `route_info` resolution.

### Connecting this deployment to the registry

Shared-link conference credentials resolve their stream server dynamically: when a participant requests credentials, the backend calls the portal's `connection-credentials` API for the `{link_id}/{type}` keys and returns the portal-signed `uri`/`token`/`cert_hash` entries. For that to work, this deployment must be registered on both sides.

The registration is automated by three `mix init.*` tasks. For a local deployment the `./init.sh` script runs the whole sequence — it chains the outputs and can write the `ssak_` secret straight to a file with `--ssak-file`:

```bash
./init.sh --ssak-file ../stream_server/ssak_key
```

Or run the tasks by hand, in order — each prints the values the next one needs (all accept `--output-format json`):

```bash
dotenv -e .env mix init.stream_server_admin.application  # → application_id, aak_ api_key
dotenv -e .env mix init.admin.stream_service --app-id <application_id> --api-key <aak_...>
dotenv -e .env mix init.stream_server_admin.stream_server --app-id <application_id>  # → ssak_ api_key
```

See "Initializing a fresh deployment" in the repo-root `README.md` for the full walkthrough.

To do the same by hand in the portal UIs:

1. In `/stream-server-admin`, create (or reuse) an **application** under `/stream-server-admin/applications` and assign it the stream servers that should serve it — set each server's **country** (`/stream-server-admin/stream-servers` → edit country) so per-country pools resolve correctly.
2. Mint an `aak_` **application API key** for that application at `/stream-server-admin/api-keys` and copy the secret (shown once).
3. In `/admin/stream-service/apps`, create a **stream service app** with the **same UUID** as the portal application and this deployment's base URL as its host (e.g. `http://localhost:4000`), then paste the `aak_` secret into its **API keys** (`/admin/stream-service/apps` → keys for that app).
4. Mark the app **`self`** via its per-row toggle — at most one non-deleted app may carry the flag. The backend uses the self app's host + enabled API key secret (at most one API key may be enabled per app) to call `connection-credentials`.

If no app is marked `self` (or it has no enabled API key), shared-link credential requests fail with `503`. Remote `422` responses (e.g. no server in the resolved country) pass through as `422`.

## Signaling server admin portal

A third administrative UI lives under `/signaling-server-admin`, forwarded from the main router to `VideoConferenceWeb.SignalingServerAdminPortal.Router` (`lib/video_conference_web/signaling_server_admin_portal/router.ex`). It manages the registry of signaling servers and the third-party applications that integrate with them — applications (each bound to a `channel_name`), application↔server assignments, portal-global JWT signing keys, and API keys.

Like the stream portal it uses its **own database**: `VideoConference.SignalingServerAdminPortal.Repo` backed by `SIGNALING_SERVER_ADMIN_DATABASE_PATH`, with migrations in `priv/signaling_server_admin_portal_repo/migrations`.

**Browser UI** — email/password auth via `SignalingServerAdminPortal.AdminAuth`, cookie sessions, same default credentials `admin@admin.com` / `admin` seeded by migration — change immediately on any real deployment.

- **Sign in:** `http://localhost:4000/signaling-server-admin/log-in`
- **Dashboard:** `http://localhost:4000/signaling-server-admin`
- **Settings:** `/signaling-server-admin/settings` — change password (expires all sessions)
- **Applications:** `/signaling-server-admin/applications` — manage applications and their `channel_name`; issue application (`saak_`) credentials under `/applications/api-keys`
- **Signaling servers:** `/signaling-server-admin/signaling-servers` — manage servers (unique `host`, optional `country`), assign them to applications, and issue signaling server (`sigak_`) credentials under `/signaling-servers/api-keys`
- **Signing keys:** `/signing-server-admin/signing-keys` — register or generate JWT signing key pairs; the first enabled key signs join tokens and its record id is the JWT `kid`

**JSON API** — authenticated by the `X-API-Key` header via the `ApiKeyAuth` plug, which assigns `conn.assigns.api_credential`. The secret prefix selects the credential type: `sigak_` = signaling server key (`signaling_server_api_keys`), `saak_` = application key (`application_api_keys`). A `saak_` credential additionally requires its owning application to be enabled — a key on a disabled application is indistinguishable from an unknown one. All auth failures return the same `401 {"errors": {"detail": "Unauthorized"}}`. The `GET .../api/public/signaling-server/public-key` endpoint is exempt — it serves public key material and needs no credentials (an `X-API-Key` header is ignored).

| Endpoint | Credential | Purpose |
|----------|------------|---------|
| `GET /signaling-server-admin/api/public/signaling-server/public-key?id=` | none (public) | Fetch an enabled signing key's public material by its record id (the JWT `kid`) |
| `POST /signaling-server-admin/api/application/shared-link-connection-credentials` | `saak_` | Issue connection credentials for one participant of one shared link: resolve `{"country_code", "shared_link_id", "participant_id"}` to `{"uri", "topic", "token", "country_code"}`. `country_code` is an ISO alpha-2 code or the `"any"` wildcard (whole assigned pool, including servers without a country); the server is rendezvous-selected from the application's assigned pool so every participant of a shared link lands on the same signaling server. `uri` is `<scheme>://<host>/socket` (scheme from `SIGNALING_SERVER_SOCKET_SCHEME`, `ws`/`wss`, default `wss`); `topic` is `shared_link_conference:<application_id>/<shared_link_id>`; `token` is a join JWT (1 h expiry) signed by the portal's first enabled signing key. Only applications bound to the `shared_link_conference` channel are served. Errors: `400` malformed body (non-alpha-2/`"any"` country code, empty or >64-char `shared_link_id`, non-integer `participant_id`), `401` wrong credential type (`sigak_`), `422` unsupported channel or unsatisfiable `country_code` (body names the code), `503` no usable signing key. |

```bash
curl -X POST "https://host/signaling-server-admin/api/application/shared-link-connection-credentials" \
  -H "X-API-Key: saak_<uuid>_<random>" \
  -H "Content-Type: application/json" \
  -d '{"country_code": "de", "shared_link_id": "conf-abc", "participant_id": 7}'
# → {"uri": "wss://sig1.example.test/socket",
#    "topic": "shared_link_conference:<application_id>/conf-abc",
#    "token": "<jwt>",
#    "country_code": "de"}
```

**`shared_link_id` is exposed to the signaling tier** — it is embedded verbatim in `topic` and in the JWT `shared_link_id` claim, both readable by signaling servers, so it must not carry sensitive information.

**Event store** — same shape as the stream portal: `SignalingServerAdminPortal.EventStore` with listener processes configured under `config :video_conference, :signaling_server_admin_portal` (`event_listeners`, `event_listener_poll_interval`; `socket_scheme` configures the API's `uri` scheme).

**LiveView + `forward` caveat** — same as `/admin` and `/stream-server-admin`: the router keeps `/signaling-server-admin`-prefixed **mirror `live` routes** solely for `route_info` resolution.

## Docker

### Build

```bash
docker build -t video_conference .
```

### Run in detached mode

```bash
docker run -d \
  --name video_conference \
  -p 4000:4000 -p 4040:4040 \
  -v "/path/to/certs/folder/on/host/machine/certs:/app/certs:ro" \
  -e PHX_SERVER=true \
  -e PHX_HOST=localhost \
  -e PORT=4040 \
  -e JWT_SECRET="xxxxxxxxxxxxxxxxx" \
  -e SECRET_KEY_BASE="xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx" \
  -e SSL_KEY_PATH=/app/certs/server.key \
  -e SSL_CERT_PATH=/app/certs/server.crt \
  video_conference
```

### Run in foreground

```bash
docker run --name video_conference \
  -p 4000:4000 -p 4040:4040 \
  -v "/path/to/certs/folder/on/host/machine/certs:/app/certs:ro" \
  -e PHX_SERVER=true \
  -e PHX_HOST=localhost \
  -e PORT=4040 \
  -e JWT_SECRET="xxxxxxxxxxxxxxxxx" \
  -e SECRET_KEY_BASE="xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx" \
  -e SSL_KEY_PATH=/app/certs/server.key \
  -e SSL_CERT_PATH=/app/certs/server.crt \
  video_conference
```

Notes:

- `SECRET_KEY_BASE` must be 64 characters long (`mix phx.gen.secret`)

### Moving an image to another machine

Archive the image:

```bash
docker save -o video_conference.tar video_conference:latest
```

Load and run it on the target machine:

```bash
docker load -i video_conference.tar

docker run -d -p 4000:4000 -p 4040:4040 video_conference
```

See [release requirements](https://hexdocs.pm/mix/Mix.Tasks.Release.html#module-requirements) for the target architecture/vendor/ABI compatibility notes.

## Deployment

The [`deploys`](../deploys) project automates all of this — an Ansible project
provisions the host (app user, FHS dirs, TLS cert, env file, systemd unit) and
release scripts build, push, and activate releases. See
[deploys/README.md](../deploys/README.md) and the
[Deploy scripts](#deploy-scripts) section below. The subsections here describe
the equivalent manual steps.

### Copying a release out of a container

`docker create` creates a container from an image without starting it:

```bash
docker create --name temp-video_conference video_conference

docker cp temp-video_conference:/app /path/to/release/folder

docker rm temp-video_conference
```

Archive the release:

```bash
cd /path/to/release/folder

tar -czvf video_conference.tar.gz ./app
```

### Deploying to a remote server

A quick example — read up on which directory, system users, and file permissions are appropriate before using this in production.

Copy the archive to the remote server:

```bash
scp ./video_conference.tar.gz root@remote_ip:/path/to/destination/
```

```bash
ssh user@remote_host "mkdir -p /path/to/directory"
```

Decompress on the remote server:

```bash
tar -xvf video_conference.tar.gz
```

### systemd service

```bash
cd /etc/systemd/system/
nano backend.service
```

```ini
[Unit]
Description=Video conference backend

[Service]
Type=simple
User=backend
Environment=HOME=/var/lib/backend
Environment=ERL_CRASH_DUMP=/var/lib/backend/erl_crash.dump
EnvironmentFile=/etc/backend/backend.env
WorkingDirectory=/opt/backend/current/app
ExecStart=/opt/backend/current/app/bin/backend start
ExecStop=/opt/backend/current/app/bin/backend stop
AmbientCapabilities=CAP_NET_BIND_SERVICE
Restart=on-failure
RestartSec=5s
StandardOutput=journal
StandardError=journal
SyslogIdentifier=backend
ProtectSystem=strict
PrivateTmp=yes
ReadWritePaths=/var/lib/backend

[Install]
WantedBy=multi-user.target
```

More parameters: [execution environment configuration](https://manpages.debian.org/trixie/systemd/systemd.exec.5.en.html)

`User=backend` runs the release as the dedicated app user — `HOME=/var/lib/backend`
gives the BEAM a writable home (crash dumps, cookie). `AmbientCapabilities` lets
the unprivileged user bind `:443` (drop it when serving on a port ≥ 1024).
`ProtectSystem=strict` + `ReadWritePaths` confines writes to the app state dir.

`EnvironmentFile` is used to set environment variables — `/etc/backend/backend.env`
(owned `root:backend`, mode `0640`):

```bash
PHX_SERVER=true
PHX_HOST="your IP"
PORT=443
JWT_SECRET="generate_a_random_secret"
SECRET_KEY_BASE="generate_with_mix_phx_gen_secret"
SECRET_KEY_TO_ENCRYPT_PRIVATE_KEY="generate_with_mix_phx_gen_secret"
SSL_KEY_PATH=/etc/ssl/private/server.key
SSL_CERT_PATH=/etc/ssl/certs/server.crt
SIGNALING_SERVER_SOCKET_SCHEME=wss
DATABASE_PATH=/var/lib/backend/prod.db
STREAM_SERVER_ADMIN_DATABASE_PATH=/var/lib/backend/stream_server_admin.db
SIGNALING_SERVER_ADMIN_DATABASE_PATH=/var/lib/backend/signaling_server_admin.db
```

Set ownership and permissions:

```bash
sudo chown root:root backend.service
sudo chmod 644 backend.service
```

Apply changes and manage the service:

```bash
sudo systemctl daemon-reload

systemctl start backend
systemctl stop backend
systemctl restart backend
systemctl status backend
systemctl enable backend
```

## Certificates

HTTP/3 requires a certificate. Create a directory for certificates (read up on where to store certs and the right permissions):

```bash
mkdir -p /home/certs
```

Self-signed certificate example:

```bash
openssl req -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -keyout server.key \
  -x509 -days 13 -out server.crt \
  -subj "/CN=localhost" \
  -addext "subjectAltName=DNS:localhost,IP:127.0.0.1,IP:10.42.0.1"
```

## Logs

If the service is configured with:

```ini
StandardOutput=journal
StandardError=journal
```

view the app logs with:

```bash
journalctl -fu backend.service
```

### Log rotation

If the service uses:

```ini
StandardOutput=journal
StandardError=journal
SyslogIdentifier=backend
```

you can use `logrotate` and `rsyslog`.

## Deploy scripts

The release lifecycle scripts live in [`deploys/scripts/`](../deploys/scripts)
(run them from `deploys/`). The pipeline is three decoupled steps — build a
tarball locally, push it to the host, flip the `current` symlink. Remote
access is SSH as `backend@<host>` with the deploy admin key installed by
`provision.yml` — never root.

Build a release into a local folder (via `Dockerfile.deb12` + Docker):

```bash
cd ../deploys
scripts/gen_release.sh ../backend /tmp/backend/releases
# creates /tmp/backend/releases/<timestamp>/app.tar.gz
```

Copy a release to a remote server (extracts under
`/opt/backend/releases/<timestamp>/`):

```bash
scripts/push_release.sh backend <host-ip> /tmp/backend/releases [timestamp]
```

Activate a release — flips `/opt/backend/current`, sources
`/etc/backend/backend.env`, runs `bin/migrate`, and restarts
`backend.service` (authorized by the app user's polkit rule — no sudo):

```bash
scripts/switch_release.sh backend <host-ip> [timestamp]
```

Omit `[timestamp]` on push/switch to use the newest release. Rollback:
re-run `switch_release.sh` with an older timestamp.

See [deploys/README.md](../deploys/README.md) for host provisioning,
certificates, and the full workflow.
