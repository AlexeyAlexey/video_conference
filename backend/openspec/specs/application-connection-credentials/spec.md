# Application Connection Credentials Specification

## Purpose

Issues signaling server connection credentials — a websocket URI, a
channel topic, and a signed join JWT — to an authenticated application
over the signaling server admin portal API, resolving the server
deterministically so all participants of a conference reach the same
server.

## Requirements

### Requirement: Connection credentials endpoint accepts application credentials only

The connection credentials endpoint SHALL be served at
`POST /signaling-server-admin/api/application/shared-link-connection-credentials`
and accept only `saak_` credentials. A request authenticated with a
`sigak_` credential SHALL be rejected with 401, even when the
credential itself is valid and enabled.

#### Scenario: Application credential reaches the endpoint

- **WHEN** a request presents a valid enabled `saak_` secret
- **THEN** the request is authorized as that key's application

#### Scenario: Signaling server credential rejected

- **WHEN** a request presents a valid enabled `sigak_` secret
- **THEN** the endpoint rejects it with 401

### Requirement: Shared link conference channel required

The endpoint SHALL serve only applications whose `channel_name` is
`shared_link_conference`. A request authenticated as an application
bound to any other channel SHALL be rejected with 422.

#### Scenario: Shared link conference application accepted

- **WHEN** the authenticated application's `channel_name` is
  `shared_link_conference`
- **THEN** the request proceeds to credential resolution

#### Scenario: Other channel rejected

- **WHEN** the authenticated application's `channel_name` is
  `phone_call`
- **THEN** the endpoint rejects it with 422

### Requirement: Credentials request validation

The request body SHALL carry a `country_code` — an ISO 3166-1 alpha-2
code or the `"any"` wildcard, matched case-insensitively and normalized
to lowercase — a non-empty `shared_link_id` string of at most 64
characters, and an integer `participant_id`. Requests violating these
rules SHALL be rejected with 400.

#### Scenario: Malformed body rejected

- **WHEN** the body is missing `country_code`, `shared_link_id`, or
  `participant_id`, or any value fails its rule
- **THEN** the endpoint rejects it with 400

#### Scenario: Shared link id too long rejected

- **WHEN** `shared_link_id` exceeds 64 characters
- **THEN** the endpoint rejects it with 400

#### Scenario: Country code normalized

- **WHEN** a request carries `country_code` `"US"`
- **THEN** it resolves as `"us"` and the response echoes `"us"`

### Requirement: Unsatisfiable country fails the request

When no assigned signaling server matches the requested
`country_code`, the endpoint SHALL reject the request with 422. The
`"any"` wildcard SHALL be unsatisfiable only when the application has
no assigned signaling servers at all.

#### Scenario: No server in country

- **WHEN** the application has no assigned signaling server in the
  requested country
- **THEN** the endpoint rejects the request with 422

#### Scenario: Wildcard with empty pool

- **WHEN** `country_code` is `"any"` and the application has no
  assigned signaling servers
- **THEN** the endpoint rejects the request with 422

### Requirement: Same shared link converges on one server

For each request the endpoint SHALL select one server from the pool by
hashing `channel_name`, the application id, and `shared_link_id`
together with each server's identity and choosing the highest-ranked
server (rendezvous selection), ignoring `load`. Resolution is
stateless: the same application, `shared_link_id`, and assigned pool
SHALL always produce the same server, so every participant of a shared
link lands on the same signaling server.

#### Scenario: Repeated resolution is stable

- **WHEN** two requests carry the same `shared_link_id` under the same
  application while the assigned pool is unchanged
- **THEN** both resolve to the same signaling server

#### Scenario: Different participants share a server

- **WHEN** two requests carry the same `shared_link_id` but different
  `participant_id` values
- **THEN** both resolve to the same signaling server

### Requirement: Wildcard country resolves against the full assigned pool

A `country_code` of `"any"` SHALL resolve against every signaling
server assigned to the application — all countries plus servers with
no `country` set — using the same rendezvous selection.

#### Scenario: Wildcard spans all assignments

- **WHEN** a request carries `country_code` `"any"` and the application
  has assigned servers in several countries
- **THEN** the server is selected from the whole assigned pool

### Requirement: Connection credentials response

On success the endpoint SHALL respond 200 with `{uri, topic, token,
country_code}`. `uri` SHALL be `<scheme>://<host>/socket` where `host`
is the selected server's `host` and `scheme` is the deployment's
configured socket scheme (`ws` or `wss`, defaulting to `wss` when the
configuration is absent or unrecognized). `topic` SHALL be
`<channel_name>:<application_id>/<shared_link_id>`. `country_code` SHALL echo the
normalized request value.

#### Scenario: Successful response shape

- **WHEN** a valid request resolves a server and no socket scheme is
  configured
- **THEN** the response carries `wss://<host>/socket`, the topic, the
  token, and the normalized `country_code`

#### Scenario: Scheme from configuration

- **WHEN** the configured socket scheme is `ws` and a request resolves
  a server
- **THEN** the response `uri` begins with `ws://`

### Requirement: Join token signed by a portal signing key

The `token` SHALL be a JWT signed by the portal's first enabled,
non-deleted signing key (ordered by `inserted_at`): the JWT `kid`
header SHALL be the key's record id and `alg` the key's `algorithm`.

#### Scenario: Signed by the first enabled key

- **WHEN** several enabled signing keys exist
- **THEN** the token's `kid` is the record id of the earliest-inserted
  enabled non-deleted key

### Requirement: Join token claims

Claims SHALL carry `topic_prefix` equal to `<channel_name>`,
`topic_postfix` equal to `<application_id>/<shared_link_id>`,
`shared_link_id`, integer `participant_id`, `application_id` equal to
the application's id, `host` equal to the selected server's `host`,
and `exp` supplied by the caller — the endpoint defaults it to one
hour from issue.

#### Scenario: Claims carry join data

- **WHEN** a token is issued for `shared_link_id` "abc", participant 7
- **THEN** it carries `topic_prefix` `"shared_link_conference"`,
  `topic_postfix` `"<application_id>/abc"`, `shared_link_id` "abc",
  `participant_id` 7, `application_id`, `host`, and an `exp` about
  one hour out

### Requirement: Missing signing key fails credential issuance

When the portal has no enabled, non-deleted signing key or its stored
private key cannot be decrypted, the request SHALL fail with 503 and
no credentials are issued.

#### Scenario: No usable signing key

- **WHEN** every signing key is disabled or deleted
- **THEN** the endpoint rejects the request with 503

### Requirement: Shared link id is exposed to the signaling tier

The `shared_link_id` SHALL be embedded verbatim in the `topic` and the
JWT claims, where signaling servers can read it. Documentation SHALL
warn that `shared_link_id` must not carry sensitive information.

#### Scenario: Id appears in topic and token

- **WHEN** credentials are issued
- **THEN** the `shared_link_id` appears verbatim in `topic` and in the
  JWT `shared_link_id` claim
