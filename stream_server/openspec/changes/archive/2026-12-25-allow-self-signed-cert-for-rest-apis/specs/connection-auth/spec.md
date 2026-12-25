# Spec Delta

## ADDED Requirements

### Requirement: Configurable TLS verification bypass for portal requests
The system SHALL provide a configuration setting that disables TLS
certificate verification for requests to the stream server admin
portal, so deployments whose `STREAM_ADMIN_URL` serves a self-signed
certificate can resolve public keys. The setting SHALL be documented
as not suitable for production use.

#### Scenario: self-signed portal certificate is accepted
- **WHEN** the setting is enabled and `STREAM_ADMIN_URL` is an HTTPS
  endpoint presenting a self-signed certificate
- **THEN** the public key request succeeds and key resolution proceeds

#### Scenario: default keeps standard TLS verification
- **WHEN** the setting is removed or disabled
- **THEN** requests to the admin portal use standard TLS certificate
  verification and self-signed certificates are rejected

#### Scenario: production warning is documented
- **WHEN** a developer reads the configuration
- **THEN** a comment states that the setting must not be enabled in a
  production environment
