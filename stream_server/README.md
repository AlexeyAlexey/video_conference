# StreamServer

An Elixir HTTP/3 (WebTransport) media relay server built on
[`webtransport`](https://github.com/benoitc/erlang-webtransport) —
a pure-Erlang WebTransport server on top of `quic` and `h2`.
Authenticated clients join a room and exchange audio/video stream data
with the other participants in real time.

Used by:

- [Video Conference app](https://github.com/AlexeyAlexey/video_conference)
- [Video Conference vite](https://github.com/AlexeyAlexey/video_conference_vite)
- **All-in-one setup:** [videoconference_docker_compose](https://github.com/AlexeyAlexey/videoconference_docker_compose) — runs all three apps together

## How it works

1. A client opens a WebTransport session to `https://<host>:<port>/?auth_token=<jwt>`.
2. The JWT is verified against a trusted host's public key (RS256). Its claims
   (`room_id`, `participant_id`) identify which room the client joins.
3. The session subscribes to a PubSub topic named after the room.
   Incoming packets are stamped with the sender's `participant_id` and fanned
   out to every other participant in the room.
4. Datagrams are echoed back to the sender.

## Requirements

- **Elixir ~> 1.19** and **Erlang/OTP 28** (see `.tool-versions`)
- **rebar3** — compiles the Erlang deps (`webtransport`, `quic`, `h2`);
  bootstrapped by `mix local.rebar` when missing
- **dotenv-cli** — used to load environment variables in dev/test
- UDP access to the server port (QUIC)

## Quick start

Ubuntu/Debian:

```bash
sudo apt update
sudo apt install dotenv-cli
```

Set up environment variables (see the table below — `.env.example` shows the format):

```bash
cp .env.example .env
# edit .env: set SSL_KEY_PATH / SSL_CERT_PATH / STREAM_ADMIN_URL
```

Install dependencies and start the server:

```bash
mix deps.get
dotenv -e .env iex -S mix
```

## Environment variables

| Variable | Required | Description |
|---|---|---|
| `MIX_ENV` | yes | `dev` or `prod` |
| `HOST` | yes | Interface to bind, e.g. `localhost` or `0.0.0.0` |
| `PORT` | yes | Port to listen on, e.g. `4433` |
| `SSL_KEY_PATH` | yes | Path to the TLS private key |
| `SSL_CERT_PATH` | yes | Path to the TLS certificate |
| `STREAM_ADMIN_URL` | yes | Base URL of the stream server admin portal |

### Self-signed admin portal certificate

`config/runtime.exs` configures `Req` to accept self-signed
certificates for `STREAM_ADMIN_URL` requests (needed when the admin
portal is served over HTTPS without a trusted cert):

```elixir
config :stream_server, :stream_admin_req_opts,
  connect_options: [transport_opts: [verify: :verify_none]]
```

**Do not enable this in a production env** — it disables TLS peer
verification for every request to the admin portal.

## TLS certificates

### mkcert

A tool like [`mkcert`](https://github.com/FiloSottile/mkcert) is handy for
generating locally-trusted certificate files for development.

### Self-signed certificate

```bash
openssl req -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -keyout server.key \
  -x509 -days 12 -out server.crt \
  -subj "/CN=localhost" \
  -addext "subjectAltName=DNS:localhost,IP:127.0.0.1,IP:10.42.0.1"
```

The validity period must not exceed 14 days — browsers reject
self-signed certificates with a longer lifetime when
`serverCertificateHashes` is used. Add any LAN IPs you connect through
to `subjectAltName`.

Get the SHA-256 fingerprint (needed by the JS client below):

```bash
openssl x509 -in server.crt -outform DER | openssl dgst -sha256 -hex
# e.g. 380f661e9e24c0b9bcb2d760302e8290417fafa3227cb967f41ddd5a7a9ac5bb
```

## Connecting from the browser (JavaScript)

With a self-signed certificate, `serverCertificateHashes` is required:

```javascript
const StreamServer = new WebTransport(`https://localhost:4433/authToken`, {
  serverCertificateHashes: [
    {
      algorithm: "sha-256",
      value: hexToBytes("380f661e9e24c0b9bcb2d760302e8290417fafa3227cb967f41ddd5a7a9ac5bb")
    }
  ]
});
```

With a trusted certificate:

```javascript
const StreamServer = new WebTransport(`https://localhost:4433/authToken`);
```

## Authentication

The client passes a JWT in the query string: `?auth_token=<jwt>`.
The token's `kid` header selects the public key: the server resolves it
from `StreamServer.Auth.PublicKeyCache` or fetches it from the admin
portal, then verifies the signature with the algorithm the portal
declares for the key (`RS256`, `ES256`, `EdDSA`, ...).

Required claims:

```json
{
  "room_id": "conference/audio/42",
  "application_id": "app-1",
  "participant_id": 42,
  "stream_type": "audio",
  "custom_params": {}
}
```

- `room_id` — the PubSub topic / room to join (namespaced as
  `application_id/room_id` on the server)
- `application_id` — prefixes the `room_id`, isolating PubSub topics per
  application
- `participant_id` — integer stamped into every packet the client sends
- `stream_type` — `"audio"`, `"video"`, or `"event"`
- `custom_params` — optional map, passed through to the session handler

## Media packet format

Clients send packets framed as:

```
<<'M', 'S', payload_length::32, payload>>
```

The server rewrites the header to embed the sender's `participant_id`
before broadcasting to the room:

```
<<'M', 'S', 'E', extended_length::32, participant_id::32, payload>>
```

See `StreamServer.PackageStreamHandler.Package` for the framing parser.

## Tests

```bash
cp .env.test.example .env.test  # set SSL paths first
dotenv -e .env.test mix test
```

## Docker

```bash
# Debian 12 variant: docker build -f Dockerfile.deb12 -t stream_server .
docker build -t stream_server .

docker run --name stream_server \
  -p 4433:4433/tcp -p 4433:4433/udp \
  -v "/path/to/certs/on/host:/app/certs:ro" \
  -e MIX_ENV=prod \
  -e HOST="0.0.0.0" \
  -e PORT=4433 \
  -e STREAM_ADMIN_URL="http://localhost:4000" \
  -e SSL_KEY_PATH=/app/certs/server.key \
  -e SSL_CERT_PATH=/app/certs/server.crt \
  stream_server
```

Archive an image and copy it to another machine:

```bash
docker save -o stream_server-app.tar stream_server:latest
```

Load it on the other machine and run it:

```bash
docker load -i stream_server-app.tar
# then: docker run ...
```

## Deploying to a remote server

The [`deploys`](../deploys) project automates deployment: an Ansible project
provisions the host (the `stream_server` app user, FHS dirs, the media TLS
cert, `/etc/stream_server/stream_server.env`, `stream_server.service`), and
the release scripts build, push, and activate releases — see
[Deploy scripts](#deploy-scripts) below and
[deploys/README.md](../deploys/README.md). The subsections here describe the
equivalent manual steps — in production, review which system user,
directories, and permissions are appropriate for your setup.

### Extracting the release from the image

`docker create` makes a container from an image without starting it,
so the release can be copied out:

```bash
docker create --name temp-stream_server stream_server
docker cp temp-stream_server:/app /path/to/release/folder
docker rm temp-stream_server

cd /path/to/release/folder
tar -czvf stream_server.tar.gz ./app
```

Copy it to the remote server and decompress:

```bash
scp ./stream_server.tar.gz root@remote_ip:/home/stream_server
# on the remote server:
tar -xvf stream_server.tar.gz
```

### systemd service

If you want file-based logs:

```bash
mkdir /var/log/stream_server
```

Create the unit file:

```bash
nano /etc/systemd/system/stream_server.service
```

```ini
[Unit]
Description=Video conference stream server

[Service]
Type=simple
User=stream_server
Environment=HOME=/var/lib/stream_server
Environment=ERL_CRASH_DUMP=/var/lib/stream_server/erl_crash.dump
EnvironmentFile=/etc/stream_server/stream_server.env
WorkingDirectory=/opt/stream_server/current/app
ExecStart=/opt/stream_server/current/app/bin/stream_server start
ExecStop=/opt/stream_server/current/app/bin/stream_server stop
Restart=on-failure
RestartSec=5s
StandardOutput=journal
StandardError=journal
SyslogIdentifier=stream_server
NoNewPrivileges=yes
ProtectSystem=strict
PrivateTmp=yes
ReadWritePaths=/var/lib/stream_server

[Install]
WantedBy=multi-user.target
```

See `man systemd.exec` for more
[execution environment options](https://manpages.debian.org/trixie/systemd/systemd.exec.5.en.html).

The `EnvironmentFile` (`/etc/stream_server/stream_server.env`, owned
`root:stream_server` mode `0640`) provides the runtime environment
variables:

```
MIX_ENV=prod
HOST="your ip"
PORT=4433
STREAM_ADMIN_URL="https://your-backend"
SSL_KEY_PATH=/etc/ssl/private/media.key
SSL_CERT_PATH=/etc/ssl/certs/media.crt
```

Set ownership and permissions, then enable the service:

```bash
sudo chown root:root /etc/systemd/system/stream_server.service
sudo chmod 644 /etc/systemd/system/stream_server.service
sudo systemctl daemon-reload

systemctl start stream_server
systemctl stop stream_server
systemctl restart stream_server
systemctl status stream_server
systemctl enable stream_server
```

### Logs

Follow the service logs with:

```bash
journalctl -fu stream_server.service
```

With `StandardOutput=journal` / `StandardError=journal` /
`SyslogIdentifier=...` in the unit file, you can also use
`rsyslog` + `logrotate` for file-based log rotation.

### Deploy scripts

The release lifecycle scripts live in [`deploys/scripts/`](../deploys/scripts)
(run them from `deploys/`). Remote access is SSH as `stream_server@<host>`
with the deploy admin key installed by `provision.yml` — never root.

```bash
cd ../deploys
scripts/gen_release.sh ../stream_server /tmp/stream_server/releases
scripts/push_release.sh stream_server <host-ip> /tmp/stream_server/releases [timestamp]
scripts/switch_release.sh stream_server <host-ip> [timestamp]
```

The release ships no `bin/migrate`, so a switch only flips
`/opt/stream_server/current` and restarts `stream_server.service`
(authorized by the app user's polkit rule — no sudo). Omit `[timestamp]` to
use the newest release; re-run with an older one to roll back. The service
binds `HOST:PORT` on **UDP+TCP** — make sure the host/cloud firewall allows
inbound UDP 4433.

**Media cert rotation:** `certs.yml` generates the 12-day `media.crt` /
`media.key` pair (WebTransport `serverCertificateHashes` pinning needs a
short-lived cert) and writes its DER SHA-256 to
`deploys/provision/certs/media.sha256`. On renewal, re-run `certs.yml`, set
the stream server's `cert_hash` in the backend admin portal
(`/stream-server-admin/stream-servers`) to that value, then restart
`stream_server.service`. See [deploys/README.md](../deploys/README.md) for
the full procedure.

## Ringtone

To send an mp3 file through an audio stream, prepend the packet header
described in [Media packet format](#media-packet-format):

```elixir
# 1. Read the file as binary
file_binary = File.read!("/path/to/mp3/file/chunk0.mp3")
file_binary_size = byte_size(file_binary)

# 2. Combine header and file data
new_binary_data = <<"M", "S", file_binary_size::32, 2::8>> <> file_binary

# 3. Save to a new file (optional)
File.write!("/path/to/mp3/file/chunk0.mp3", new_binary_data)
```
