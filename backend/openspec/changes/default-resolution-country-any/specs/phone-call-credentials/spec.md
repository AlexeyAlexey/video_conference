# Spec Delta

## MODIFIED Requirements

### Requirement: Calls carry a resolution country

Each phone call record MAY store a `country` — an ISO alpha-2 code or
nothing — that is the single source of the `country_code` used for
stream server resolution. A stored country SHALL be a supported ISO
alpha-2 code; a call with no stored country SHALL resolve with
`country_code` `"any"`. The credential request carries no country
parameter.

#### Scenario: Call created without a country

- **WHEN** a call is created and no country is provided by the caller
- **THEN** the call's country is unset and resolution uses
  `country_code` `"any"`

#### Scenario: Call created with a country

- **WHEN** a call is created with country `"de"`
- **THEN** the call stores `"de"` and resolution uses `country_code`
  `"de"`

#### Scenario: Unsupported country rejected

- **WHEN** a call is created with a `country` that is not a supported
  ISO alpha-2 code — including the `"any"` wildcard
- **THEN** the call is not created
