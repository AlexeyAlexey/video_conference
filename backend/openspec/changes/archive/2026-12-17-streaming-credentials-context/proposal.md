# Proposal

## Why

Stream-credential issuance has no home of its own. The logic that
resolves the `self` stream service credential and signing parameters,
calls the remote `connection-info` endpoint, and builds per-type
`switchboard_*` URIs lives inside `TelephoneSwitchboard` — and is
duplicated verbatim between `SharedLinks.ConnectionCredentials` and
`PhoneCalls`. The signaling side already got its own context
(`VideoConference.Signaling.SharedLink`, added by the archived
`signaling-credentials-via-portal` change); the stream side needs the
same encapsulation so "how we get stream credentials" has one owner.

## What Changes

- Add `VideoConference.Streaming` — a credential context mirroring
  `VideoConference.Signaling`:
  - `Streaming.SharedLink` facade +
    `SharedLink.ConnectionCredentials.execute(link_id:, country_code:,
    stream_types:, participant_id:)` — builds the `keys` list, resolves
    connection info, and builds conference credentials.
  - `Streaming.PhoneCall` facade +
    `PhoneCall.ConnectionCredentials.execute(...)` — the same pipeline
    for phone calls, taking scalar call fields (`phone_call_id`,
    `called_at`, `country_code`, parties, `direction`) rather than the
    `PhoneCall` schema, so `Streaming` does not depend on
    `TelephoneSwitchboard` modules.
  - `Streaming.ConnectionInfo` — the single owner of
    `self_credential` / `self_signing_parameters` /
    `RestAPI.connection_info` calls and their error mapping, replacing
    the helper block currently copy-pasted in both switchboard callers.
- Move `TelephoneSwitchboard.ConnectionCredentials.for/1` to
  `Streaming.ConnectionCredentials` and
  `TelephoneSwitchboard.AuthToken` to `Streaming.AuthToken` — both are
  pure stream-credential minting (JWTs the stream server verifies
  against the app's published signing key).
- `TelephoneSwitchboard.SharedLinks.ConnectionCredentials` becomes a
  thin orchestrator: link lookup, password gate, `participant_id`
  minting, then `Streaming.SharedLink` + `Signaling.SharedLink`, and
  the response-envelope merge.
- `TelephoneSwitchboard.PhoneCalls.connection_credentials/1` keeps
  call-domain logic (self-call check, `fetch_or_create_call`) and
  delegates the stream half to `Streaming.PhoneCall`.
- No behavior change: the `TelephoneSwitchboard` facade, controllers,
  `PhoneChannel`, and the credentials JSON envelope are unchanged.

## Capabilities

### New Capabilities

### Modified Capabilities

## Impact

- **New code**: `lib/video_conference/streaming/shared_link.ex`,
  `lib/video_conference/streaming/shared_link/connection_credentials.ex`,
  `lib/video_conference/streaming/phone_call.ex`,
  `lib/video_conference/streaming/phone_call/connection_credentials.ex`,
  `lib/video_conference/streaming/connection_info.ex`.
- **Moved code**: `telephone_switchboard/connection_credentials.ex` →
  `streaming/connection_credentials.ex`;
  `telephone_switchboard/auth_token.ex` → `streaming/auth_token.ex`
  (module names updated to `VideoConference.Streaming.*`).
- **Changed code**:
  `telephone_switchboard/shared_links/connection_credentials.ex`
  (slimmed to orchestration), `telephone_switchboard/phone_calls.ex`
  (stream half delegated), plus `alias` updates.
- **Tests**: `telephone_switchboard/connection_credentials_test.exs`
  and `auth_token_test.exs` move under
  `test/lib/video_conference/streaming/`; `AuthTokenTestHelper` is
  renamed; facade-level tests (`shared_links`,
  `shared_link_public_controller`, `phone_calls`) keep covering the
  orchestration and response contract unchanged.
- **Unchanged**: every external contract — HTTP endpoints, channel
  replies, JSON envelope fields, remote API calls, and the
  `conference-credentials` / `phone-call-credentials` spec behavior.
  Pure refactor; `skip_specs: true`.
