# Spec Delta

## ADDED Requirements

### Requirement: Source the stream server API key from a reload-free location
The system SHALL resolve the secret sent in the `X-API-Key` header from
`STREAM_ADMIN_API_KEY_FILE` — a file whose trimmed content is re-read on
a short refresh interval — when that variable is set, and from the
`STREAM_ADMIN_API_KEY` environment variable otherwise. A periodic
re-read that fails or yields empty content SHALL keep the previous key,
and a source that is missing, unreadable, or empty at boot SHALL prevent
startup.

#### Scenario: key read from file at boot
- **WHEN** `STREAM_ADMIN_API_KEY_FILE` points to a readable file
- **THEN** the file's trimmed content is sent as the `X-API-Key` secret

#### Scenario: rotated key is picked up without restart
- **WHEN** the file's content changes while the server is running
- **THEN** portal requests use the new key within the refresh interval

#### Scenario: unreadable or empty file keeps the previous key
- **WHEN** a periodic re-read of the file fails or yields only
  whitespace
- **THEN** the previous key remains in use and a warning is logged

#### Scenario: missing or empty file at boot prevents startup
- **WHEN** the configured file does not exist or is empty at startup
- **THEN** the application fails to boot

#### Scenario: file source takes precedence over the env var
- **WHEN** both `STREAM_ADMIN_API_KEY_FILE` and
  `STREAM_ADMIN_API_KEY` are set
- **THEN** the file is the source

#### Scenario: env var is the fallback source
- **WHEN** `STREAM_ADMIN_API_KEY_FILE` is unset
- **THEN** `STREAM_ADMIN_API_KEY` provides the secret
