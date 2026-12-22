# Frontend Serving Specification

## Purpose

Serves the built frontend as a TLS-secured single public origin: host nginx
delivers the static SPA from `/var/www/frontend/current` and proxies the
backend's API and websocket paths, so browsers trust one certificate and
one address.

## Requirements

### Requirement: TLS-served static site
A system web server on the frontend host SHALL serve the static site from
`/var/www/frontend/current` over HTTPS on the frontend listen port (`8443`),
terminating TLS with the shared media certificate. The port SHALL NOT
collide with the backend's `:443`.

#### Scenario: Site served over HTTPS
- **WHEN** a client requests `https://<frontend-host>:8443/` after a release
  is activated
- **THEN** the server responds with the site's `index.html` over a TLS
  session using the media certificate

#### Scenario: No port collision with backend
- **WHEN** the frontend and backend slots share one host
- **THEN** the frontend listens on `8443` and the backend continues to bind
  `443`

### Requirement: Single-origin proxy
The web server SHALL proxy the backend's dynamic paths (`/phones`,
`/phone_book`, `/shared_link`, `/conference`, `/socket`, `/live`, and
subpaths) — including websocket upgrades — to the backend's HTTPS endpoint.
All other paths SHALL fall back to `index.html` for client-side routing.

#### Scenario: API request proxied
- **WHEN** a client requests `https://<frontend-host>:8443/shared_link/<id>`
  or opens the Phoenix socket at `/socket`
- **THEN** the request is forwarded to the backend with the `Host`,
  `X-Forwarded-*`, and websocket `Upgrade`/`Connection` headers preserved

#### Scenario: SPA fallback
- **WHEN** a client requests a path outside the proxied set
- **THEN** the server responds with `index.html`

### Requirement: Origin-derived build configuration
The frontend release SHALL be built with `VITE_*` values pointing at the
frontend's own public origin (scheme `https`, its `host`, port `8443`,
websocket scheme `wss`), so the browser needs only the one origin and one
trusted certificate. These values SHALL be supplied to the release build,
not read from the host at runtime.

#### Scenario: Bundle targets own origin
- **WHEN** a release is built for a frontend host
- **THEN** the built bundle's API and websocket endpoints resolve to
  `https://<frontend-host>:8443` / `wss://<frontend-host>:8443`

#### Scenario: Rebuild for a different origin
- **WHEN** the same source is built for a host with a different `host` or
  port
- **THEN** the produced bundle differs, proving the values are build-time
  inputs
