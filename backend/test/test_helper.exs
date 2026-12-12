Code.require_file("support/fixtures/known_hosts_fixtures.exs", __DIR__)
Code.require_file("support/fixtures/stream_server_admin_portal_fixtures.exs", __DIR__)
Code.require_file("support/fixtures/signaling_server_admin_portal_fixtures.exs", __DIR__)

ExUnit.start()
Ecto.Adapters.SQL.Sandbox.mode(VideoConference.Repo, :manual)
Ecto.Adapters.SQL.Sandbox.mode(VideoConference.StreamServerAdminPortal.Repo, :manual)
Ecto.Adapters.SQL.Sandbox.mode(VideoConference.SignalingServerAdminPortal.Repo, :manual)
