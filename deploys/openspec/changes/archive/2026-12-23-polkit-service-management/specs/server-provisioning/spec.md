# Spec Delta

## REMOVED Requirements

### Requirement: Scoped service restart privilege
**Reason**: The sudoers mechanism is replaced by per-unit polkit
authorization — sudo is no longer part of app service management.
**Migration**: Run `systemctl <verb> <service>` directly as the app user;
`sudo` invocations are denied once the sudoers entry is removed.

## ADDED Requirements

### Requirement: Scoped service management privilege
Each app user that owns a systemd service SHALL be authorized — through a
polkit rule, not sudo — to run `systemctl` `start`, `stop`, `restart`,
`try-restart`, `reload`, `reload-or-restart`, `try-reload-or-restart`, and
`reset-failed` on its own unit only. No other administrative action SHALL be
granted. A slot with no service SHALL get no rule.

#### Scenario: Manage own service without sudo
- **WHEN** the app user runs `systemctl restart <own-service>` (or any
  whitelisted verb) over SSH with no agent and no sudo
- **THEN** the command succeeds

#### Scenario: Extra flags cannot break authorization
- **WHEN** the app user runs `systemctl restart <own-service> --no-pager`
  or with any other systemctl flags
- **THEN** the command is still authorized, because the grant matches the
  unit and verb, not the command line

#### Scenario: Cannot manage other services
- **WHEN** the app user attempts `systemctl restart` on a different unit
- **THEN** the operation is denied

#### Scenario: Cannot escalate beyond the unit
- **WHEN** the app user attempts `systemctl daemon-reload`,
  `systemctl enable`, or `systemctl mask` on any unit
- **THEN** the operation is denied

#### Scenario: Static app has no service privilege
- **WHEN** provisioning runs for a slot with no service (the frontend)
- **THEN** no polkit rule exists for that user and it cannot manage any
  unit
