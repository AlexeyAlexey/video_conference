# Tasks

## 1. Wildcard pool in `Applications.ConnectionInfo`

- [x] 1.1 Extend `valid_entry?/1` and `resolve/2` in
  `lib/video_conference/stream_server_admin_portal/applications/connection_info.ex`
  so `"any"` (after the existing downcase normalization) is a valid
  `country_code` whose pool is every stream server assigned to the
  application — including servers with `country` `nil` — reusing
  `Applications.stream_servers(country_codes: [])` and the existing
  rendezvous selection; `"any"` is unsatisfiable only when nothing is
  assigned. Verify with new `connection_info_test.exs` cases: an `"any"`
  entry resolves from the whole assigned pool and echoes `"any"`, a
  lone `nil`-country server satisfies `"any"`, `"ANY"` resolves as
  `"any"`, and zero assigned servers returns
  `{:error, :unprocessable_entity, ["any"]}`
  (`dotenv -e .env.test mix test test/lib/video_conference/stream_server_admin_portal/applications/connection_info_test.exs`).
- [x] 1.2 Update the `@moduledoc`/`@doc` text in `connection_info.ex`,
  the `Applications.connection_info/1` doc, and
  `ConnectionInfoController.show`'s `@doc` so `country_code` is
  documented as an alpha-2 code or the `"any"` wildcard; verify
  `mix compile` succeeds with no warnings.

## 2. Endpoint coverage

- [x] 2.1 Update
  `test/video_conference_web/stream_server_admin_portal/controllers/connection_info_controller_test.exs`:
  drop `%{"key" => "a", "country_code" => "any"}` from the malformed-400
  params list and add cases — 200 resolving `"any"` from the full
  assigned pool (including a `nil`-country server) echoing `"any"`, and
  422 naming `"any"` when nothing is assigned. Verify
  `dotenv -e .env.test mix test test/video_conference_web/stream_server_admin_portal/controllers/connection_info_controller_test.exs`
  passes.

## 3. Verification

- [x] 3.1 Run `dotenv -e .env.test mix precommit` and fix any issues it
  reports.

## Workflow follow-up

- Archive the change once implementation is complete and reviewed
  (`/openspec-archive-change`).
