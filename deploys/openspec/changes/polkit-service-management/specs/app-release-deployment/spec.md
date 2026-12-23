# Spec Delta

## REMOVED Requirements

### Requirement: Restart through scoped sudo
**Reason**: The deploy path no longer uses sudo at all — the app user is
authorized over its own unit by polkit, so nothing in a routine deploy
invokes a root command.
**Migration**: `switch_release.sh` and manual operations run
`systemctl restart <service>` directly as the app user; any tooling or
habit that prepends `sudo` must drop it.

## ADDED Requirements

### Requirement: Restart through per-unit authorization
For service-backed apps the restart step SHALL be a plain
`systemctl restart <service>` executed by the app user and authorized by
its per-unit grant — no root SSH access and no `sudo` invocation is used
during a routine deploy. Static releases SHALL require no privileged call
at all.

#### Scenario: Deploy without root SSH or sudo
- **WHEN** the full push-and-switch flow runs
- **THEN** every remote command authenticates as the app user and the only
  privileged operation is `systemctl restart <service>` authorized by the
  per-unit grant

#### Scenario: Static deploy needs no privilege
- **WHEN** the frontend push-and-switch flow runs
- **THEN** every remote command authenticates as the `frontend` user and
  no service-management call is made
