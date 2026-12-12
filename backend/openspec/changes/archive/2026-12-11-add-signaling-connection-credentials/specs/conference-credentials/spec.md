# Spec Delta

## ADDED Requirements

### Requirement: Conference credentials include signaling server connection options

Issued shared-link conference credentials SHALL include a `signaling_server_opts` map carrying the fields a client needs to join the signaling channel: `uri` — a `ws://` URI pointing at the signaling server's socket endpoint, `topic` — the channel topic `shared_link_conference:<link_id>`, and `token` — the participant's signaling join JWT.

#### Scenario: Response carries the signaling opts

- **WHEN** shared-link conference credentials are issued
- **THEN** the response includes a `signaling_server_opts` map alongside the existing stream server fields and `participant_id`

#### Scenario: Opts carry uri, topic, and token

- **WHEN** the response carries `signaling_server_opts`
- **THEN** `uri` addresses the signaling server socket endpoint, `topic` is `shared_link_conference:` suffixed with the request's `link_id`, and `token` is the signaling join JWT

### Requirement: Signaling join token claims

The `token` in `signaling_server_opts` SHALL be a JWT signed RS256 with the configured signaling private key, carrying a `topic_prefix` claim equal to `"shared_link_conference:"`, a `shared_link_id` claim equal to the link's `link_id`, an integer `participant_id` claim equal to the issued `participant_id`, and an `exp` claim that is present and unexpired.

#### Scenario: Token verifies against the signaling public key

- **WHEN** the `token` is verified with the public half of the configured signaling key
- **THEN** it carries `topic_prefix` `"shared_link_conference:"`, the request's `shared_link_id`, the issued integer `participant_id`, and a future `exp`

#### Scenario: Participant identity is shared across credentials

- **WHEN** credentials are issued for a shared link
- **THEN** the signaling token's `participant_id` equals the `participant_id` used by the stream `auth_token`s and returned in the response

### Requirement: Signaling configuration comes from environment

The signaling server URL SHALL be read from `SIGNALING_SERVER_URL` and the signing private key from `SIGNALING_SERVER_PRIVATE_KEY`. When the URL is missing or the key is missing or invalid, the credentials request SHALL fail as 503 — the same surface as a missing self credential — and no credentials are issued.

#### Scenario: Signaling URL is missing

- **WHEN** `SIGNALING_SERVER_URL` is not configured and credentials are requested
- **THEN** the conference credentials request is rejected with 503

#### Scenario: Signaling private key is missing or invalid

- **WHEN** `SIGNALING_SERVER_PRIVATE_KEY` is unset or not a usable private key and credentials are requested
- **THEN** the conference credentials request is rejected with 503
