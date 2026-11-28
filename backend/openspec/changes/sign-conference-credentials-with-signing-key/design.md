# Design

## Context

`SharedLinks.ConnectionCredentials.provide_credentials/1` resolves the
self stream service credential (`StreamService.self_credential/0` →
`{:ok, host, secret}`), calls `RestAPI.connection_info/3`, then builds
per-type URIs via `TelephoneSwitchboard.ConnectionCredentials.for/1`,
whose tokens come from `AuthToken.generate_token/1` — a fixed
`Joken.Signer.create("RS256", %{"pem" => config_private_key})`. Signing
keys already live in `stream_service_signing_keys` (per app, `key_id` =
remote public-key record id = JWT `kid`, AES-256-GCM `private_key`,
`algorithm`, `enabled`, `deleted_at`). Unlike API keys, an app may have
several enabled signing keys at once.

## Goals / Non-Goals

**Goals:**

- Conference tokens carry `kid` and are signed by the self app's first
  enabled signing key (by `inserted_at`), using the key's `algorithm`.
- Missing/unusable signing parameters fail the request as 503, like a
  missing self credential.

**Non-Goals:**

- The `phone_call` clause of `ConnectionCredentials.for/1` — it keeps
  the config-key signer.
- Enforcing one-enabled-key-per-app or rotating keys — selection is
  deterministic, not exclusive.

## Decisions

### Resolve signing parameters in `StreamService`, mirroring `self_credential/0`

Add `self_signing_parameters/0` (name pending) returning
`{:ok, %{application_id: app_id, key_id: kid, private_key: pem,
algorithm: alg}}` — the app's `id` rides along so the JWT `kid` header
can encode `application_id/key_id`, replacing the hardcoded
`host: "local"` claim. A single
app-driven query left-joins `signing_keys` filtered to
`enabled == true and not is_nil(key_id) and is_nil(deleted_at)`,
ordered by `inserted_at` ascending, `limit 1` — keeping
`{:error, :no_self_app}` (no enabled self app) distinguishable from
`{:error, :no_enabled_signing_key}`. This mirrors
`enabled_api_key_secret/2`'s self-app variant.

The `key_id IS NOT NULL` filter restricts selection to *published*
keys. The changesets already prevent enabling a key without a
`key_id`, so the filter is defensive — but it also makes the query
correct independent of write-path guarantees.

`inserted_at` ordering is the agreed definition of "first enabled":
deterministic and stable without adding a position column.

### Add `decrypt_signing_key/1` next to `decrypt_api_key/1`

Same `KeyEncryption.decrypt/1` call over the `private_key` ciphertext;
decrypt failure maps to `{:error, :no_enabled_signing_key}` from the
resolver so callers see one failure shape.

### Pass `signing_parameters:` as a required kwarg on the conference clause

`ConnectionCredentials.for(connection_type: "conference", ...,
signing_parameters: %{application_id:, key_id:, private_key:,
algorithm:})` forwards the map into token generation. The token claims
drop the old `host` field entirely — app identity lives in the `kid`
header instead. Making it a required keyword keeps the
change local to the conference path; the `phone_call` clause keeps its
existing signature and config-key token path untouched.

Alternative considered: have `AuthToken` look up the key itself —
rejected, it would pull Repo access into a pure token module and
repeat the query per stream type.

### Parameterize `AuthToken.generate_token` on the signer

`generate_token(params, %{application_id:, key_id:, private_key:,
algorithm:})` builds `Joken.Signer.create(algorithm, %{"pem" =>
private_key}, %{"kid" => "#{application_id}/#{key_id}"})` — the third
argument places the composite `kid` in the JWT protected header. The
existing `generate_token/1` (config key, RS256)
stays for the `phone_call` path.

### Failure mapping

`SharedLinks.ConnectionCredentials` treats every signing-parameters
error the way `self_credential/0` errors are treated today: log and
return `{:error, :service_unavailable}`, which the controller surfaces
as 503.

## Risks / Trade-offs

- Multiple enabled signing keys → only the earliest `inserted_at` ever
  signs. Mitigation: documented ordering; an exclusive-enable rule can
  be added later without changing this design.
- Signing key rotated while credentials flow → a deleted key nulls its
  `private_key`, so resolution falls to the next enabled key or fails
  503; already-issued tokens still verify remotely while the old remote
  public key lives.
- Non-RSA algorithms (`ES*`, `EdDSA`) → Joken's `pem` map handles the
  PEM forms JOSE produces; tests should cover at least one non-RS256
  key to prove the `alg` is honored.
