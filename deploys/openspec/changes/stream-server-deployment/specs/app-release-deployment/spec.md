# Spec Delta

## ADDED Requirements

### Requirement: Releases without migrations switch cleanly
Switching a release that ships no migrate command SHALL succeed: the
switch SHALL repoint `current`, skip the migrate step, and still restart
the service. A missing `bin/migrate` SHALL NOT abort the switch or leave
the new release unactivated.

#### Scenario: Non-database release switches
- **WHEN** `switch_release.sh stream_server <host>` runs against a release
  whose `bin/` contains no `migrate` script
- **THEN** `/opt/stream_server/current` repoints atomically and
  `systemctl restart stream_server` is issued without a migrate step
  failing

#### Scenario: Database-backed releases still migrate
- **WHEN** `switch_release.sh backend <host>` runs
- **THEN** `bin/migrate` executes with the env file loaded before the
  service restarts, exactly as before
