# Video Conference — Docker Compose

It does not work for now, because of the last changes in the code.

Runs the three-app video conference stack in Docker. This directory is part of
the video conference monorepo — see the [root README](../README.md) for an
overview of the apps. The compose file builds each app from its sibling
directory:

| Service          | Build context   | Image                          | What it is                                              |
|------------------|-----------------|--------------------------------|---------------------------------------------------------|
| `frontend`       | `../frontend`   | `videoconference/frontend`     | nginx serving the built Vite + native JS SPA            |
| `video_conference` | `../backend`  | `videoconference/video_conference` | Elixir/Phoenix backend — API + websocket, signs JWTs |
| `stream_server`   | `../stream_server` | `videoconference/stream_server` | Elixir/wtransport — WebTransport (HTTP/3) media server  |

**!** This docker compose is developed to run the app on a local dev env.

## How it works

```
Browser
  │  https://localhost:8443   (SPA + API + websocket, one origin / one cert)
  ▼
nginx (frontend)
  │  serves the SPA, and reverse-proxies /phones /phone_book /shared_link
  │  /conference /socket /live  →  video_conference:443
  ▼
video_conference (backend)   ── signs JWTs (RSA private key)
  ▲
  │  https://localhost:4433  (WebTransport, cert pinned by SHA-256 hash)
  │  stream_server verifies the JWT (RSA public key)
  ▼
stream_server (media)
```

- The browser talks to a **single origin** (`localhost:8443`) for the SPA, API and
  websocket, so it only has to trust **one** self-signed cert.
- The media path (`stream_server`) uses a **separate** self-signed cert. Because it's
  self-signed, the browser pins it via `serverCertificateHashes` — which the W3C
  WebTransport spec only allows for certs valid **≤ 2 weeks**. That's why the media
  cert is generated for **12 days**.

## Prerequisites

- Docker + Docker Compose
- `openssl` (for cert generation)
- This monorepo checked out — the compose file builds each app from its
  sibling directory (`../frontend`, `../backend`, `../stream_server`)

  To build from the remote repo instead, point `build.context` at the GitHub
  URL with a subdirectory — see the commented `context` alternatives in
  `docker-compose.yml`, e.g.
  `https://github.com/AlexeyAlexey/video_conference.git#main:backend`

## 1. Generate certificates

All certs/keys are written to `certs/`. Run the all-in-one script:

```bash
cp .env.example .env

./scripts/gen_all_certs.sh localhost

# ./scripts/gen_all_certs.sh [HOST] (default: localhost)
```

This runs the cert/key scripts plus two `.env` helpers:

| Script                          | Produces                                                        | Validity |
|---------------------------------|-----------------------------------------------------------------|----------|
| `scripts/gen_media_cert.sh`     | `certs/server.crt` + `server.key` (stream_server + backend HTTPS) **and** writes `VIDEO_CONFERENCE_APP_HTTP3_SERVER_CERT_HASH` to `.env` | **12 days** (WebTransport pin limit) |
| `scripts/gen_frontend_cert.sh`  | `certs/frontend.crt` + `frontend.key` (nginx HTTPS)             | 365 days |
| `scripts/gen_jwt_keys.sh`       | `certs/telephone_switchboard_private_key.pem` (backend signs) + `certs/jwt_local_host_public_key.pem` (stream_server verifies) | — |
| `scripts/setup_host.sh`         | writes the `*_HOST` vars (`FRONTEND_APP_VITE_HOST`, `FRONTEND_APP_VITE_MANAGER_SERVER_HOST`, `VIDEO_CONFERENCE_APP_PHX_HOST`, `VIDEO_CONFERENCE_APP_HTTP3_SERVER_HOST`) to `.env` | — |
| `scripts/video_conference_app.sh` | writes `VIDEO_CONFERENCE_APP_SECRET_KEY_BASE` and `VIDEO_CONFERENCE_APP_SECRET_KEY_TO_ENCRYPT_PRIVATE_KEY` to `.env` | — |

You can also run any of them individually, e.g. to refresh just the expiring media
cert:

```bash
./scripts/gen_media_cert.sh        # default 12 days
./scripts/gen_media_cert.sh 10     # or a custom number of days (must be <= 12)
```

> **Note:** the media cert expires in 12 days. Re-run `./scripts/gen_media_cert.sh`
> (then `docker compose up -d --force-recreate`) before it lapses, or the browser
> will stop accepting the pinned cert.

## 2. Configure

Create `.env` from the template (the media-cert hash is filled in by
`gen_media_cert.sh`):

```bash
cp .env.example .env
```

`.env` holds the `*_APP_*` variables consumed by `docker-compose.yml` —
frontend build args, backend runtime config (`VIDEO_CONFERENCE_APP_*`) and
stream_server config (`STREAM_SERVER_APP_*`). The cert-generation scripts fill
in the cert hash, hosts and secrets for you; see `.env.example` for the full
list, including the optional `VIDEO_CONFERENCE_APP_DEFAULT_STREAM_SERVER_*`
vars that pin the credentials seeded into the stream server admin portal
database at migration time.

## 3. Build & run

```bash
docker compose build          # builds all three images (first time is slow)
docker compose up -d          # start the stack
docker compose logs -f        # follow logs
```

After (re)generating certs, force-recreate so the containers pick them up:

```bash
docker compose up -d --force-recreate
```

## 4. Use it

Open **https://localhost:8443** in your browser and accept the self-signed
certificate warning (once).

- Register a phone (the register form needs an `invitation_token`; the dev value is
  `1234321`), then log in.
- Add a contact and start a call — the media flows over WebTransport to
  `stream_server`.

### Ports

| Port | Service        | Purpose                                  |
|------|----------------|------------------------------------------|
| 8443 | frontend (nginx) | HTTPS SPA + API + websocket (main entry) |
| 443  | video_conference | HTTPS API + websocket (proxied by nginx)                   |
| 4433 | stream_server   | WebTransport media (TCP + UDP)           |

## Useful commands

```bash
docker compose ps                 # status
docker compose logs -f <service>  # logs for one service (frontend|video_conference|stream_server)
docker compose down               # stop (keeps images + data)
docker compose down -v            # stop and remove the data volume
docker compose build --no-cache   # rebuild from scratch
```

## Data & persistence

- The SQLite databases live in `./data/` (bind-mounted to `/app/data`): the main
  `prod.db` and the stream server admin portal `stream_server_admin.db`. Both are
  migrated by `/app/bin/migrate` at container start.
- Certs/keys live in `./certs/` (mounted read-only into the containers).
- Both are git-ignored.

## Troubleshooting

- **`ERR_CERT_AUTHORITY_INVALID` on the frontend** — you regenerated the frontend
  cert; re-accept the new self-signed cert in the browser.
- **WebTransport fails with a certificate error** — the media cert is expired or the
  `HTTP3_SERVER_CERT_HASH` in `.env` doesn't match `certs/server.crt`. Re-run
  `./scripts/gen_media_cert.sh` and `docker compose up -d --force-recreate`.
- **Calls fail to authenticate** — the JWT keypair is out of sync. Re-run
  `./scripts/gen_jwt_keys.sh` and `docker compose up -d --force-recreate`.
- **`getUserMedia` / camera errors in the integrated browser** — that's a browser
  permission limitation, not a stack problem.

# Remote Server

You can run the app on a remote test server

```bash
git clone https://github.com/AlexeyAlexey/video_conference.git
```

If the app works on behalf of "nobody" (65534):

```bash

cd video_conference/docker

mkdir ./data

chown -R 65534:65534 ./data
```

You can use the following command to know UID:

```bash
docker ps

docker exec -it <container_id> id
```

You should follow instructions: 

 -  [Generate certificates](#1-generate-certificates)
  
 - [Configure](#2-configure)
  
 - [Build & run](#3-build--run)

# Info

[Secrets Management](https://distr.sh/docs/agents/secrets/)

[Docker Compose Secrets](https://distr.sh/docs/agents/docker-compose-secrets/)