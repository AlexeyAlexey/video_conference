# Spec Delta

## MODIFIED Requirements

### Requirement: Country resolved from the shared link

The system SHALL resolve the country used for connection info from the
shared link's stored `country` setting — an ISO alpha-2 code or
nothing. A shared link with no stored country SHALL resolve `"any"`.
The request carries no country parameter; the link's setting is the
single source of the resolution country.

#### Scenario: Link without a country setting

- **WHEN** a participant requests credentials for a shared link that has
  no country stored
- **THEN** connection info is resolved for the `"any"` wildcard

#### Scenario: Link with a country setting

- **WHEN** a shared link's stored country is `"gb"`
- **THEN** connection info is resolved for that country

#### Scenario: Unsupported country rejected

- **WHEN** a shared link is saved with a `country` that is not a
  supported ISO alpha-2 code — including the `"any"` wildcard
- **THEN** the change is rejected and the link keeps its previous
  setting
