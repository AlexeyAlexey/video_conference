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
| Docker | [`docker/`](docker/) | Docker Compose stack that runs all three apps together behind nginx (local dev all-in-one setup) | [docker/README.md](docker/README.md) |

## How it works

```
Browser (frontend)
  │  HTTPS — SPA + REST API + Phoenix Channels (signalling)
  ▼
backend (Phoenix) ── signs stream-server JWTs (RSA private key)
  ▲
  │  WebTransport (HTTP/3) — audio/video media streams
  │  stream_server verifies the JWT (RSA public key)
  ▼
stream_server (media relay)
```

- **Signalling** (who is calling whom, shared-link management, auth) runs over Phoenix Channels and REST APIs on the backend.
- **Media** (video/audio) flows directly between the browser and the stream server over WebTransport, so it isn't blocked by the WebSocket channel.
- The backend signs JWTs (RS256) that the stream server verifies to authenticate participants and place them in rooms.

## Running

- **Everything at once (local dev):** use the Docker Compose stack — see [docker/README.md](docker/README.md).
- **Individual apps:** each app's README covers prerequisites, environment variables, and run/test commands:
  - [frontend/README.md](frontend/README.md) — `npm install`, `npm run dev`, Vitest
  - [backend/README.md](backend/README.md) — `dotenv -e .env iex -S mix phx.server`, `dotenv -e .env.test mix test`
  - [stream_server/README.md](stream_server/README.md) — `dotenv -e .env iex -S mix` (requires a Rust toolchain for the `wtransport` NIF)

## Initializing a fresh deployment

After a clean checkout (or a fresh database), the pieces have to be registered
in the backend's two admin portals before media can flow. Both portals ship
with seeded credentials `admin@admin.com` / `admin` — change them on any real
deployment.

Start the backend first (`cd backend && mix setup && dotenv -e .env mix phx.server`),
then work through the steps below.

### 1. Stream server admin portal (`/stream-server-admin`)

Sign in at <http://localhost:4000/stream-server-admin/log-in>.

1. **Create an application** at <http://localhost:4000/stream-server-admin/applications> — copy its UUID, it is needed again in step 2.
2. **Create an application API key** (`aak_` secret) at <http://localhost:4000/stream-server-admin/api-keys> — copy the secret; it is shown only once. The backend uses it to call the portal's `connection-info` API.
3. **Register the stream server** at <http://localhost:4000/stream-server-admin/stream-servers> — set its host, the SHA-256 `cert_hash` of its TLS certificate (see [stream_server/README.md](stream_server/README.md) for how to compute it), and a country code (e.g. `us`) so per-country server pools resolve.
4. **Assign the application to the stream server** — from the stream server's assign action (`/stream-server-admin/stream-servers/:id/assign`) or the application's `/applications/stream-servers` page. A server can only fetch public keys for applications it is assigned to.
5. **Create a stream server API key** (`ssak_` secret) at <http://localhost:4000/stream-server-admin/stream-servers/api-keys> — this authenticates the stream server itself when it fetches public keys from the portal. Save the secret to `stream_server/ssak_key` (see `stream_server/ssak_key.example` for the format); that file is what `STREAM_ADMIN_API_KEY_FILE` points at in the stream server's `.env`.
6. **Add a stream server public key** at <http://localhost:4000/stream-server-admin/applications/stream-server-public-keys> — paste the **public** half of the signing key pair created in the admin portal (step 2.3 below), with the same algorithm. The record's own UUID is the `public_key_id` the stream server later passes when fetching it — so it must be copied into the signing key's `key_id` (step 2.3).

### 2. Admin portal (`/admin`)

Sign in at <http://127.0.0.1:4000/admin/log-in>.

1. **Create a stream service app** at <http://127.0.0.1:4000/admin/stream-service/apps> — use the **same UUID** as the portal application from step 1.1 and this deployment's base URL as its host (e.g. `http://localhost:4000`). Enable it and mark it **`self`** via its per-row toggle — the self app's host + API key is what the backend uses to resolve stream servers for shared-link conferences.
2. **Add an API key** at <http://127.0.0.1:4000/admin/stream-service/apps/api-keys> — paste the `aak_` secret from step 1.2. At most one API key may be enabled per app.
3. **Add a signing key** at <http://127.0.0.1:4000/admin/stream-service/apps/signing-keys> — generate or paste a key pair (e.g. RS256); the private key is stored encrypted and signs the stream-server JWTs (`kid` = `<application_id>/<key_id>`). Then:
   - create the portal public-key record from its public key (step 1.6 above);
   - set the signing key's **`key_id` to that record's UUID** and enable the key — a key without `key_id` stays disabled because a JWT without a `kid` is unverifiable.

### 3. Stream server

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

### 4. Frontend

```bash
cd frontend
npm install
npm run dev                      # http://localhost:5173
```

`.env.development` must point at the backend (`VITE_MANAGER_SERVER_HOST`,
`VITE_MANAGER_HTTP_SERVER_PORT`, `VITE_MANAGER_WEBSOCKET_SERVER_PROTOCOL`).
Register a phone with an invitation token:
`http://localhost:5173/register-phone?invitation_token=1234321`.
