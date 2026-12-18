# Design

## Context

`PublicKeyController.show/2` (`GET /stream-server-admin/api/stream-server/public-key`)
resolves `application_id` + `public_key_id` params against per-application
`StreamServerPublicKey` records, gated by an enabled-application check and a
stream-server-to-application assignment check. Meanwhile
`Applications.connection_credentials/1` now signs join JWTs with the
portal-global `SigningKeys` registry (`first_enabled_signing_key/0`,
`kid` = the signing key record id), so the `kid` a stream server extracts
from a token is a `signing_keys.id` the endpoint can never resolve.

`SigningKeys` today exposes `get_signing_key!/1` — raising, and it does
not filter on `enabled` — so the controller has no non-raising
enabled + non-deleted lookup to plug into its `with` chain.

## Goals / Non-Goals

**Goals:**

- The endpoint resolves `public_key_id` against `signing_keys`,
  returning `public_key_id`, `key` (the record's `public_key` PEM), and
  `algorithm`.
- One indistinguishable not-found: missing, disabled, and soft-deleted
  keys all 404; missing or malformed `public_key_id` 400s.
- `ssak_`-only authentication stays exactly as implemented (`aak_`
  credentials still get 401).

**Non-Goals:**

- The stream server HTTP/3 service that consumes this endpoint (lives
  outside this repo) — only the portal side changes here.
- `phone_call` tokens' composite `<app_id>/<key_id>` kids and
  `stream_server_public_keys` verification (see proposal — separate
  problem).
- Removing the now write-only `stream_server_public_keys` machinery
  (public-keys API, admin LiveView, publish client, init task) or
  context functions that lose their last caller
  (`enabled_application?/1`, `assigned_to_application?/2`,
  `get_enabled_stream_server_public_key/2`) — they stay as public
  context API.

## Decisions

### Add `SigningKeys.get_enabled_signing_key/1`

A non-raising lookup returning `{:ok, %SigningKey{}} | {:error, :not_found}`
for an enabled, non-deleted key by id:

```elixir
case Repo.one(
       from k in SigningKey,
         where: k.id == ^id and k.enabled and is_nil(k.deleted_at)
     ) do
  nil -> {:error, :not_found}
  key -> {:ok, key}
end
```

Rationale: mirrors `Applications.get_enabled_stream_server_public_key/2`'s
contract, so the controller's `with` chain keeps its exact shape — fetch
returns `{:ok, key}` or the `{:error, :not_found}` the else-branch already
maps. The single `where` clause makes missing/disabled/deleted
indistinguishable by construction.

Alternatives considered:

- Reuse `get_signing_key!/1` + a separate `enabled` check — rejected: it
  raises `Ecto.NoResultsError` instead of returning a value the `with`
  chain can map, and it does not filter `enabled`, so the controller
  would need an extra guard anyway.
- Return `%SigningKey{} | nil` — rejected: breaks the `with` tuple
  convention used by every sibling step and forces a `case` in the
  controller.

### Keep the controller's `with` + error-atom structure, shrink the steps

`show/2` keeps its exact skeleton — credential check, param validation,
fetch, `else` mapping `{:error, status}` atoms through
`Plug.Conn.Status` — with the application steps deleted:

```elixir
with {:ok, _api_key} <- stream_server_credential(conn.assigns[:api_credential]),
     {:ok, public_key_id} <- validate_params(params),
     {:ok, key} <- fetch_key(public_key_id) do
  json(conn, %{public_key_id: public_key_id, key: key.public_key, algorithm: key.algorithm})
else
  {:error, status} -> error(conn, status)
end
```

`validate_params/1` becomes `Ecto.UUID.cast` on `params["public_key_id"]`
only, mapped to `{:error, :bad_request}` on miss or cast failure. The
response drops `application_id` and reads `key.public_key` (the
`SigningKey` field name for the PEM) into the existing `key` JSON field,
so the wire contract changes by exactly one removed key.

### Tolerate the removed `application_id` param rather than reject it

A request that still sends `application_id` alongside a valid
`public_key_id` succeeds — `validate_params/1` only requires
`public_key_id` and ignores extras. The spec mandates 400 for a missing
or malformed `public_key_id` only; rejecting leftover params would add a
failure mode no requirement asks for and would punish callers deploying
the old param set during rollout.

### Authorization collapses to the existing credential check

`stream_server_credential/1` (accept only `{:stream_server, key}`,
reject `{:application, _}` with `:unauthorized`) is unchanged and becomes
the whole authorization story — any enabled `ssak_` credential may fetch
any key. The `ensure_application`/`authorize` steps and the `:forbidden`
mapping disappear; the 403 branch goes away with them.

## Risks / Trade-offs

- [Old stream servers send the removed `application_id` param or a
  `stream_server_public_keys` id as `public_key_id`] → Tolerant param
  handling means a stale caller fails only when it matters: a valid
  signing-key id still resolves, an old per-application key id 404s.
  Deploy order (portal first, then stream servers) makes the endpoint
  ready before any caller depends on it.
- [A disabled signing key keeps circulating in unexpired JWTs] →
  Inherent to key rotation: 404ing the public half rejects those
  tokens, which is the intended kill-switch; rotation means issuing a
  new key and letting the old one age out.
- [Now-unused context functions linger] → Accepted: they remain public
  context API for the untouched write-only machinery; deleting them is
  a separate cleanup change, not this one.
