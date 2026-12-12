# Video Conference

An experiment in building video conferencing **without WebRTC**, using:

- [WebCodecs](https://developer.mozilla.org/en-US/docs/Web/API/WebCodecs_API) — low-level access to individual video frames and audio chunks, giving full control over how media is processed.
- [WebTransport](https://developer.mozilla.org/en-US/docs/Web/API/WebTransport_API) — a modern alternative to WebSockets, transmitting data between client and server over HTTP/3.

This is a **monorepo** containing all the apps that make up the stack. Each app has its own `README.md` with setup and run instructions.

## Apps

| App | Path | Description | Docs |
|-----|------|-------------|------|
| Frontend | [`frontend/`](frontend/) | Video conferencing PWA — Vite + vanilla JS, WebCodecs encode/decode, Tailwind + DaisyUI | [frontend/README.md](frontend/README.md) |
| Backend | [`backend/`](backend/) | Phoenix 1.8 API + Channels — phone auth, phone book, shared links, call signalling, admin portals. SQLite via `ecto_sqlite3` | [backend/README.md](backend/README.md) |
| Stream server | [`stream_server/`](stream_server/) | Elixir HTTP/3 (WebTransport) media relay built on `wtransport` — authenticated rooms that fan out audio/video packets | [stream_server/README.md](stream_server/README.md) |
| Signaling server | [`signaling_server/`](signaling_server/) | Phoenix WebSocket channel for shared-link conferences — verifies join JWTs, tracks each conference's participant roster, relays name/mute state between participants | [signaling_server/README.md](signaling_server/README.md) |
| Docker | [`docker/`](docker/) | Docker Compose stack that runs all three apps together behind nginx (local dev all-in-one setup) | [docker/README.md](docker/README.md) |

## How it works

```
Browser (frontend)
  │  HTTPS — SPA + REST API + Phoenix Channels (signalling)
  ▼
backend (Phoenix) ── signs stream-server + signaling JWTs (RSA private key)
  ▲
  │  WebTransport (HTTP/3) — audio/video media streams
  │  stream_server verifies the JWT (RSA public key)
  ▼
stream_server (media relay)

Browser ── WebSocket (Phoenix Channel) ──▶ signaling_server
        verifies the join JWT (same RSA public key)
```

- **Signalling** (who is calling whom, shared-link management, auth) runs over Phoenix Channels and REST APIs on the backend.
- **Media** (video/audio) flows directly between the browser and the stream server over WebTransport, so it isn't blocked by the WebSocket channel.
- The backend signs JWTs (RS256) that the stream server verifies to authenticate participants and place them in rooms.
- **Shared-link conference presence**: the public `conference_credentials` endpoint returns `signaling_server_opts` (`uri`, `topic`, `token`). The browser joins `shared_link_conference:<link_id>` on the signaling server, which verifies the JWT (`topic_prefix`, `shared_link_id`, integer `participant_id`, `exp` claims) and relays the participant roster plus `participant_joined` / `participant_left` / name / mute events between connected guests.

## Running

- **Everything at once (local dev):** use the Docker Compose stack — see [docker/README.md](docker/README.md).
- **Individual apps:** each app's README covers prerequisites, environment variables, and run/test commands:
  - [frontend/README.md](frontend/README.md) — `npm install`, `npm run dev`, Vitest
  - [backend/README.md](backend/README.md) — `dotenv -e .env iex -S mix phx.server`, `dotenv -e .env.test mix test`
  - [stream_server/README.md](stream_server/README.md) — `dotenv -e .env iex -S mix` (requires a Rust toolchain for the `wtransport` NIF)
  - [signaling_server/README.md](signaling_server/README.md) — `dotenv -e .env mix phx.server`, `dotenv -e .env.test mix test` (requires `JWT_PUBLIC_KEY`)

## Initializing a fresh deployment

After a clean checkout (or a fresh database), the pieces have to be registered
in the backend's two admin portals before media can flow. Both portals ship
with seeded credentials `admin@admin.com` / `admin` — change them on any real
deployment.

Start the backend first (`cd backend && mix setup`), then run the four
`mix init.*` tasks below in order — each prints the values the next one needs
(every task also accepts `--output-format json` for scripting). For a local
deployment, `backend/init.sh` runs the whole sequence in one shot — it chains
the outputs, starts `mix phx.server` for the last step, and can write the
`ssak_` secret to a file (`./init.sh --ssak-file ../stream_server/ssak_key`;
see `./init.sh --help`):

```bash
cd backend

# 1. Portal application + aak_ API key — prints application_id and the secret
dotenv -e .env mix init.stream_server_admin.application [--name NAME]

# 2. Admin-portal self app — same UUID, enabled aak_ key, generated signing key
dotenv -e .env mix init.admin.stream_service --app-id <application_id> \
    --api-key <aak_...> [--host http://localhost:4000] [--algorithm RS256]

# 3. Stream server + app assignment + ssak_ key — prints server id and secret
dotenv -e .env mix init.stream_server_admin.stream_server --app-id <application_id> \
    [--host localhost:4443] [--country us] [--cert-hash <sha256>]

# 4. Publish + enable the signing key — the ONLY step needing phx.server
#    running and reachable at the app host
dotenv -e .env mix phx.server        # keep it running in another terminal
dotenv -e .env mix init.admin.signing_key [--host http://localhost:4000]
```

- The `aak_` and `ssak_` secrets are printed **once** and never stored — save
  them. The `ssak_` value goes into `stream_server/ssak_key` (see
  `stream_server/ssak_key.example`); that file is what
  `STREAM_ADMIN_API_KEY_FILE` points at in the stream server's `.env`.
- `--cert-hash` (task 3) is the SHA-256 hash of the stream server's TLS
  certificate — needed when it uses a self-signed cert (see
  [stream_server/README.md](stream_server/README.md) for how to compute it).
  `--country` is the ISO alpha-2 code used for per-country server pools.
- `--host` (tasks 2 and 4) is this deployment's base URL — the address where
  this backend is reachable. Task 4 updates the stored host when it differs.
- Re-runs create fresh records — these tasks are run-once bootstrap; a task-3
  rerun with the same `--host` fails on the unique host constraint.
- The same records can also be managed by hand in the two portal UIs:
  `/stream-server-admin` (applications, `aak_`/`ssak_` keys, stream servers,
  public keys) and `/admin/stream-service` (apps, keys, signing keys) — see
  [backend/README.md](backend/README.md).

### Stream server

```bash
cd stream_server
cp .env.example .env
# edit .env:
#   SSL_KEY_PATH / SSL_CERT_PATH   — TLS cert (self-signed must be <= 14 days valid)
#   STREAM_ADMIN_URL=http://localhost:4000
#   STREAM_ADMIN_API_KEY_FILE=<abs path>/stream_server/ssak_key
mix deps.get
dotenv -e .env iex -S mix        # listens on HOST:PORT (default 4433, UDP/QUIC)
```

The `ssak_` secret lives in `stream_server/ssak_key`; the file is re-read every
~10s, so rotating the key is just rewriting it — no restart needed.

### Frontend

```bash
cd frontend
npm install
npm run dev                      # http://localhost:5173
```

`.env.development` must point at the backend (`VITE_MANAGER_SERVER_HOST`,
`VITE_MANAGER_HTTP_SERVER_PORT`, `VITE_MANAGER_WEBSOCKET_SERVER_PROTOCOL`).
Register a phone with an invitation token:
`http://localhost:5173/register-phone?invitation_token=1234321`.
