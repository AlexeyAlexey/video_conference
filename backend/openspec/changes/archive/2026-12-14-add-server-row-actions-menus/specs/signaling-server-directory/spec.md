# Spec Delta

## ADDED Requirements

### Requirement: Signaling server row actions menu

Each row of the portal signaling servers list SHALL offer an actions
menu containing an "Assign applications" item and an "API Keys" item.

#### Scenario: Opening the row actions menu

- **WHEN** a portal admin activates a server row's actions menu
- **THEN** the menu offers an "Assign applications" item and an
  "API Keys" item

#### Scenario: Opening the assign view from the menu

- **WHEN** a portal admin activates "Assign applications" in a server's
  actions menu
- **THEN** that server's assign view opens

#### Scenario: Opening a server's API keys from the menu

- **WHEN** a portal admin activates "API Keys" in a server's actions
  menu
- **THEN** they are taken to the signaling server API keys page
  filtered to that server
