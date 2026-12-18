# Design

## Context

See proposal.md — Why. Today `AuthUserConnection.extract_kid/1` splits
`kid` on `/` into `{app_id, key_id}`; `app_id` feeds both the portal
fetch (`?application_id=...&public_key_id=...`) and the room namespace
(`app_id <> "/" <> room_id`) baked into the auth result. The token
issuer now puts `application_id` in the signed claims and emits a bare
key id in `kid`, so both consumers lose their `app_id` source in the
header and gain a verified one in the claims.

## Goals / Non-Goals

**Goals:**
- `kid` is a single opaque public key id — no parsing, no split.
- The application id comes from the verified `application_id` claim.
- PubSub topic format unchanged: `application_id/room_id`.
- `StreamAdminKey.fetch/1` and `StreamAdminAPI.fetch_public_key/1`.
- `application_id` available in connection and stream state.

**Non-Goals:**
- Dual-format `kid` support or a transition window — coordinated
  deploy with the token issuer and portal.
- Portal-side endpoint changes (it must resolve `public_key_id` alone;
  handled out of band).
- Fixing the pre-existing `"reuired"` typo in error messages —
  consistency over cosmetics; new messages match convention.

## Decisions

### `application_id` is a required claim

Alternatives considered: (a) portal returns `application_id` with the
key material — keeps header-derived semantics but adds response
contract surface for no benefit; (b) namespace by `key_id` — loses the
human-meaningful app prefix and couples topic naming to key rotation;
(c) drop namespacing — breaks per-app isolation. The claim is verified
before use, so it is strictly more trustworthy than the unverified
header `app_id` it replaces, and the issuer controls it.

Missing or non-binary `application_id` rejects the connection, same as
the other required claims — a token without it cannot be safely
namespaced, and a silent fallback to the raw `room_id` would merge
rooms across applications.

### Auth result returns raw claims; namespacing moves to `ConnectionHandler`

`AuthUserConnection.auth/1` returns
`%{room_id: <claim>, application_id: <claim>, participant_id: _,
stream_type: _, custom_params: _}` — a faithful projection of verified
claims. `ConnectionHandler.handle_session/1` builds
`state.room_id = application_id <> "/" <> room_id` and keeps
`application_id` as its own state field.

Alternative: keep namespacing in the auth result and return both raw
and prefixed ids — rejected: two room-id fields is redundant, and the
prefix is a session-construction concern, not an authentication
output.

### `kid` needs no format validation

`extract_kid/1` only checks the header exists and is a binary. A `kid`
containing `/` (e.g. a stale `app-7/key-1`) is sent verbatim as
`public_key_id` and fails portal lookup — rejected as
"public key cannot be fetched". No client-side format gate needed;
the portal is the arbiter.

### `PublicKeyCache` untouched

The cache is keyed by the full `kid`; when `kid` *is* the key id the
existing semantics are already correct. Lookup happens before any
claim validation, exactly as today.

### `application_id` survives into stream state

`StreamHandler.handle_stream/3` does
`Map.take([:room_id, :participant_id, :stream_type, :custom_params])` —
`:application_id` is added to that list so stream state retains the
app identity for logging and future downstream use.

## Risks / Trade-offs

- Old-format `kid` tokens are rejected outright → mitigated by the
  coordinated deploy; accepted per scope.
- Key ids must be globally unique across applications on the portal →
  portal-side constraint, enforced out of band.
- `application_id` becomes attacker-controllable input to the PubSub
  topic — but only after signature verification against the portal
  key, so it is as trustworthy as any other claim.

## Migration Plan

1. Portal accepts `public_key_id`-only lookups (out of band).
2. Issuer emits bare `key_id` kids and the `application_id` claim.
3. Deploy this change; old-format tokens begin failing at portal
   lookup.

Rollback: revert server and issuer together — no mixed-mode window.
