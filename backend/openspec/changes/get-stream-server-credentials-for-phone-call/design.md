# Design

## Context

Phone-call credentials currently run a two-step local pipeline:
`Streaming.ConnectionInfo.execute/1` resolves each
`<phone_call_id>/<type>` key to a `url`/`cert_hash` via the remote
`connection-info` endpoint on the `self` stream service app, then
`Streaming.ConnectionCredentials.for/1` mints a join JWT locally with
the self app's published signing key (`Streaming.AuthToken`). The
shared-link flow already delegates both steps to the remote
`connection-credentials` endpoint
(`Streaming.SharedLink.ConnectionCredentials` +
`AdminPortal.StreamService.RestAPI.connection_credentials/3`), which
this change mirrors for phone calls. See proposal.md for motivation.

Endpoint contract (remote, `POST
/stream-server-admin/api/application/connection-credentials`,
`aak_`-authenticated):

- Request: `%{keys: [%{key, country_code, stream_type}] (1..4),
  participant_id: integer}`. `key` ≤ 64 chars, embedded verbatim as
  the JWT `room_id`; `country_code` an alpha-2 code or `"any"`;
  `stream_type` one of `"video"`, `"audio"`, `"any"`.
- Response 200: `[%{key, country_code, stream_type, uri,
  cert_hash?, token}]` in request order; `uri` is
  `"https://<host>?auth_token=<token>"`.
- Errors: `422` with `%{errors: %{detail, country_codes}}` for
  unsatisfiable countries; other statuses and transport failures are
  opaque errors.

## Goals / Non-Goals

**Goals:**

- `Streaming.PhoneCall.connection_credentials/1` takes
  `phone_call_id`, `country_code`, `participant_id`, `stream_types`
  and delegates resolution+signing to the remote endpoint.
- One `keys` entry per stream type:
  `%{key: "phone_call/<type>/<phone_call_id>", country_code:
  <input>, stream_type: <type>}`.
- `PhoneCalls.connection_credentials/1` (public signature unchanged:
  `from_host_id`, `from`, `to_host_id`, `to`, `direction`,
  `stream_types`) derives `participant_id` as the requesting party's
  phone — `from` for `outcome`, `to` for `income` — and passes
  `country_code: "any"`.
- Response envelope unchanged:
  `switchboard_<type>_uri` / `switchboard_<type>_server_cert_hash`.
- Remove `Streaming.ConnectionInfo`, `Streaming.ConnectionCredentials`,
  `Streaming.AuthToken` (zero remaining callers).

**Non-Goals:**

- No changes to `TelephoneSwitchboard.connection_credentials/1`'s
  dispatch signature or `PhoneChannel` message handling — replies
  stay `{:ok, credentials}` / `{:error, detail}`.
- No reintroduction of the call's stored `country` for resolution
  (`"any"` is passed for now; the parameter exists so a later change
  can pass `PhoneCall.country/1` without re-shaping the API).
- No participant-id return field in the reply (the phone-call client
  does not consume one, unlike the shared-link flow).
- No support for `"event"` stream types — the endpoint's allowed set
  is `video`/`audio`/`any`.

## Decisions

- **Mirror `Streaming.SharedLink.ConnectionCredentials` verbatim.**
  Same `with` chain (`self_credential` → remote call →
  `build_credentials`), same error mapping (`{:error, 422, body}` →
  remote `detail` string; everything else → logged
  `{:error, :service_unavailable}`), same entry adaptation keyed on
  the echoed `stream_type`. Rationale: two near-identical flows are
  easier to audit than one flow plus a bespoke variant; the module
  even shares the `switchboard_*` output shape. Alternative
  considered: extract a shared helper — rejected for now since the
  shared-link version is itself small and the phone-call keys differ
  in shape (no participant field, different key prefix).
- **`participant_id` = the requesting party's phone, computed in
  `PhoneCalls`.** `PhoneCalls` already holds `from`/`to`/`direction`
  for call resolution, so it derives `participant_id` (`outcome` →
  `from`, `income` → `to`) and passes it down. `Streaming.PhoneCall`
  stays direction-free. This preserves the existing "requester's own
  phone" semantics — an earlier draft flipped it to the peer's phone;
  corrected during implementation.
- **`country_code` as an explicit parameter, `"any"` at the call
  site.** Keeps `Streaming.PhoneCall` free of
  `TelephoneSwitchboard` schema access (no cross-context `Repo`
  read for the call's `country`), and matches
  `Streaming.SharedLink`'s signature shape. Alternative: load the
  `PhoneCall` inside `Streaming` — rejected, it couples the
  streaming layer to switchboard persistence for a value the caller
  already has.
- **Delete the local signing stack rather than leave it dormant.**
  `Streaming.ConnectionInfo`, `Streaming.ConnectionCredentials`,
  `Streaming.AuthToken` have no callers after this change and no
  other planned consumers; keeping them preserves a second, stale
  minting path.

## Risks / Trade-offs

- [Token contract flip: `kid` = portal key record id and no
  `custom_params`] → confirmed the stream server does not consume
  call claims; portal keys are the designed trust root for stream
  servers (`portal-public-stream-server-keys`).
- [`"any"` widens resolution to the whole assigned pool, losing the
  stored-country pinning] → accepted for now; `country_code` is a
  parameter so pinning can return without an API change.
- [Each party's token embeds their own phone as `participant_id`]
  → same semantics as today; ids differ per side and `room_id` still
  scopes the call.
- [Endpoint caps `keys` at 4 and `stream_type` at
  `video`/`audio`/`any`] → today only `["audio", "video"]` is
  requested; a future `"event"` stream needs endpoint support first.
