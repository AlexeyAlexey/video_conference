# AI Coding Agent Instructions - StreamServer

## Project Overview

This is an **Elixir HTTP3/WebTransport server** using the [`webtransport`](https://github.com/benoitc/erlang-webtransport) library (pure Erlang, on top of `quic` + `h2`) for real-time communication (video conferencing, phone calls).

### Key Technologies
- **Elixir 1.19+** with OTP supervision trees
- **webtransport** - Erlang WebTransport-over-HTTP/3 server (`:webtransport_handler` behaviour)
- **PubSub** - For message broadcasting between participants
- **JWT authentication** with RS256 signatures

---

## Build & Development Commands

```bash
# Install dependencies
mix deps.get

# Compile
mix compile

# Run tests
dotenv -e .env.test mix test

# Start dev server (requires environment variables)
dotenv -e .env iex -S mix  # or run manually with required env vars
```

### Release Build
```bash
./deploys/gen_release.sh local_dir remote_dir
```

---

## Architecture Overview

```
StreamServer.Application (OTP Application)
├── Registry (AudioPhoneCallManager, VideoPhoneCallManager) - Unique name registration
├── StreamServer.WebtransportListener - Wraps :webtransport.start_listener/2 (HTTP3 server)
├── PubSub - Message bus for participants
└── DynamicSupervisors
    ├── StreamServer.AudioPhoneCallManagerSupervisor
    └── StreamServer.VideoPhoneCallManagerSupervisor
```

### Core Modules

| Module | Purpose |
|--------|---------|
| `StreamServer.WebtransportHandler` | `:webtransport_handler` callbacks: `init/3` (JWT auth), stream data, room broadcast, datagrams |
| `StreamServer.WebtransportListener` | GenServer wrapping `:webtransport.start_listener/2` + monitor |
| `StreamServer.AuthUserConnection` | JWT auth pipeline: `kid` → portal key fetch/cache → verify → namespaced room |
| `StreamServer.PhoneCallManager` | Orchestrates audio/video phone calls |
| `StreamServer.AudioPhoneCallManager` / `VideoPhoneCallManager` | GenServers for individual call sessions |

---

## Authentication Flow

1. Client sends JWT token in URL query: `https://localhost:4433/authToken?auth_token=xxx`
2. `SessionParameters.parse/1` extracts query params including `auth_token`
3. `AuthUserConnection.auth/1` reads the `kid` header (a bare public key id) via `Joken.peek_header/1` — tokens without a `kid` are rejected; the value is used verbatim, never split
4. The public key is resolved from `StreamServer.Auth.PublicKeyCache` (ETS, 60s TTL) or fetched from the admin portal via `StreamServer.Auth.StreamAdminKey.fetch/1`:
   `GET {STREAM_ADMIN_URL}/stream-server-admin/api/public/stream-server/public-key?id=...` — a public endpoint, no credential header is sent
5. `AuthToken.verify_token/3` verifies the signature using the algorithm the portal declares for the key (`RS256`, `ES256`, `EdDSA`, ...), not a hardcoded one
6. `WebtransportHandler.init/3` namespaces the session `room_id`: `application_id/room_id` — the verified `application_id` claim prefixes the claim's `room_id`, isolating PubSub topics per application; `application_id` is also kept as a session attribute

### JWT Claims Format

The `kid` header is the bare public key id that selects the verification key. Required claims:

```json
{
  "room_id": "conference/audio/42",
  "application_id": "app-1",
  "participant_id": 123,
  "stream_type": "audio|video|event",
  "custom_params": {}
}
```

---

## Phone Call Architecture

- **DynamicSupervisor** creates one supervisor per call (audio/video separated)
- **Call ID format:** `"phone_call/#{from}/#{to}"`
- **Two directions:** `"outcome"` (caller) and `"income"` (receiver)
- **Features:**
  - 30-second waiting time for receiver response
  - Ringtone playback during wait
  - Reconnection handling

### PubSub Topics
```
"{stream_type}/phone_call/{from}/{to}"
# Example: "audio/phone_call/user1/user2"
```

---

## Configuration

### Required Environment Variables

```bash
MIX_ENV=dev|prod
HOST="0.0.0.0"  # or "localhost"
PORT=4433
SSL_KEY_PATH=/path/to/server.key
SSL_CERT_PATH=/path/to/server.crt
STREAM_ADMIN_URL="http://localhost:4000"  # Backend base URL hosting the stream server admin portal
```

`config/runtime.exs` also sets `:stream_admin_req_opts` with
`connect_options: [transport_opts: [verify: :verify_none]]` so requests
to `STREAM_ADMIN_URL` accept self-signed certificates. You should NOT
enable this in a production env.

### Certificate Requirements
- Self-signed certificates supported (for dev)
- Validity limited to ≤13 days (browser requirement)
- Certificate hash required in JavaScript client for self-signed certs

**Generate certificate:**
```bash
openssl req -newkey ec -pkeyopt ec_paramgen_curve:prime256v1 -nodes -keyout server.key \
  -x509 -days 12 -out server.crt \
  -subj "/CN=localhost" \
  -addext "subjectAltName=DNS:localhost,IP:127.0.0.1"
```

---

## JavaScript Client Setup

```javascript
// For self-signed certificates, serverCertificateHashes is required:
const StreamServer = new WebTransport(`https://localhost:4433/authToken`, {
  serverCertificateHashes: [
    {
      algorithm: "sha-256",
      value: hexToBytes("certificate_hash_here")
    }
  ]
});

// For trusted certificates:
const StreamServer = new WebTransport(`https://localhost:4433/authToken`);
```

---

## Key Conventions

1. **Registry Usage:** Audio/Video phone call managers registered with unique keys
2. **Supervisor Strategy:** `:one_for_one` for dynamic call supervisors
3. **State Management:** GenServer with `{:ok, pid}` or `{:error, {:already_started, pid}}`
4. **Error Handling:** Custom error messages in auth flow (see `AuthUserConnection.auth/1`)
5. **Logging:** Use `Logger.info/error` with structured data for debugging

---

## Common Tasks

### Adding a New Phone Call Feature
1. Update `PhoneCallManager` or create new GenServer under `phone_call_manager/`
2. Register in appropriate DynamicSupervisor
3. Room messages arrive in `WebtransportHandler.handle_info({:room_stream, ...})` — the session subscribes once in `init/3`

### Modifying Authentication
1. Update `AuthToken.verify_token/3` for JWT claims structure
2. Modify `AuthUserConnection.auth/1` to handle new claim formats
3. Key resolution lives in `StreamAdminKey` (portal fetch) and `PublicKeyCache` (60s ETS cache)

---

## Debugging Tips

- List bound listeners: `:webtransport.listeners()` / `:webtransport.listener_info(StreamServer.WebtransportListener)`
- Check registry entries: `Registry.lookup(AudioPhoneCallManager, call_id)`
- View supervisor tree: `Supervisor.which_children(StreamServer.AudioPhoneCallManagerSupervisor)`
