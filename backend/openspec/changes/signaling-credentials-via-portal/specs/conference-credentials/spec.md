# Spec Delta

## ADDED Requirements

### Requirement: Signaling credentials resolved through the self signaling service app

For each valid request the system SHALL resolve signaling connection
credentials by calling the remote `shared-link-connection-credentials`
endpoint on the `host` of the signaling service app marked `self` on
the `shared_link_conference` channel, authenticating with that app's
enabled API key secret. The request SHALL carry the shared link's
resolved country as `country_code`, the `link_id` as `shared_link_id`,
and the issued `participant_id`.

#### Scenario: Resolution uses the self app's credential

- **WHEN** a participant requests credentials and a
  `shared_link_conference` signaling service app is marked `self` with
  an enabled API key
- **THEN** the remote `shared-link-connection-credentials` call is made
  to the self app's `host` with its decrypted secret

#### Scenario: The link's resolved country is sent

- **WHEN** a shared link's settings configure a country such as `"gb"`
- **THEN** the remote request carries `country_code` `"gb"`

#### Scenario: Link without a country resolves the wildcard

- **WHEN** the shared link has no stored country
- **THEN** the remote request carries `country_code` `"any"`

### Requirement: Signaling resolution failures surface an error

When the remote signaling resolution cannot produce credentials, the
request SHALL fail instead of returning credentials. A remote response
reporting no signaling server for the resolved country SHALL be
surfaced as 422; a missing `self` app or enabled key, remote
authentication failure, and transport or other remote failures SHALL
be surfaced as 503.

#### Scenario: Country with no signaling server

- **WHEN** the remote `shared-link-connection-credentials` call answers
  422 for the resolved country
- **THEN** the conference credentials request is rejected with 422

#### Scenario: Self signaling app not configured

- **WHEN** no `shared_link_conference` signaling service app is marked
  `self`, or the self app has no enabled API key
- **THEN** the conference credentials request is rejected with 503

#### Scenario: Remote unreachable

- **WHEN** the remote `shared-link-connection-credentials` call fails
  at transport level or answers with another error status
- **THEN** the conference credentials request is rejected with 503

## MODIFIED Requirements

### Requirement: Conference credentials include signaling server connection options

Issued shared-link conference credentials SHALL include a `signaling_server_opts` map carrying the fields a client needs to join the signaling channel: `uri` — the socket endpoint of the signaling server selected by the remote `shared-link-connection-credentials` call, `topic` — the channel topic `shared_link_conference:<application_id>/<link_id>` returned by that call, and `token` — the participant's signaling join JWT.

#### Scenario: Response carries the signaling opts

- **WHEN** shared-link conference credentials are issued
- **THEN** the response includes a `signaling_server_opts` map alongside the existing stream server fields and `participant_id`

#### Scenario: Opts carry uri, topic, and token

- **WHEN** the response carries `signaling_server_opts`
- **THEN** `uri` addresses the resolved signaling server's socket endpoint, `topic` is `shared_link_conference:` suffixed with the self application's id and the request's `link_id`, and `token` is the signaling join JWT returned by the remote call

### Requirement: Signaling join token claims

The `token` in `signaling_server_opts` SHALL be the join JWT issued by the remote `shared-link-connection-credentials` endpoint — signed with the portal's enabled signing key so that the key's `algorithm` is the JWT `alg` and the key's record id is the `kid` header — carrying a `topic_prefix` claim equal to `shared_link_conference`, a `topic_postfix` claim equal to `<application_id>/<link_id>`, a `shared_link_id` claim equal to the link's `link_id`, an `application_id` claim equal to the self application's id, a `host` claim naming the resolved server, an integer `participant_id` claim equal to the issued `participant_id`, and an `exp` claim that is present and unexpired.

#### Scenario: Token verifies against the signaling public key

- **WHEN** the `token` is verified with the public half of the portal's
  enabled signing key
- **THEN** it carries `topic_prefix` `shared_link_conference`,
  `topic_postfix` `<application_id>/<link_id>`, the request's
  `shared_link_id` and `application_id`, the resolved server's `host`,
  the issued integer `participant_id`, and a future `exp`

#### Scenario: Participant identity is shared across credentials

- **WHEN** credentials are issued for a shared link
- **THEN** the signaling token's `participant_id` equals the `participant_id` used by the stream `auth_token`s and returned in the response

## REMOVED Requirements

### Requirement: Signaling configuration comes from environment

**Reason**: Signaling credentials are no longer minted locally — they
are resolved by calling the remote `shared-link-connection-credentials`
endpoint on the self signaling service app, which selects the server
and signs the join token with a managed portal signing key. The
`SIGNALING_SERVER_URL` / `SIGNALING_SERVER_PRIVATE_KEY` env config and
the local token signer are removed.

**Migration**: Register an enabled `shared_link_conference` signaling
service app in the admin portal, paste its `saak_` API key, and mark
the app `self`; ensure the signaling server trusts the portal's
enabled signing key. Remove `SIGNALING_SERVER_URL` and
`SIGNALING_SERVER_PRIVATE_KEY` from the deployment environment.
