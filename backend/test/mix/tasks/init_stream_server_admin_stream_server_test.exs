defmodule Mix.Tasks.Init.StreamServerAdmin.StreamServerTest do
  use VideoConference.DataCase, async: false

  alias VideoConference.StreamServerAdminPortal.Applications
  alias VideoConference.StreamServerAdminPortal.StreamServers

  @task "init.stream_server_admin.stream_server"

  setup do
    shell = Mix.shell()
    level = Logger.level()
    Mix.shell(Mix.Shell.Process)

    on_exit(fn ->
      Mix.shell(shell)
      Logger.configure(level: level)
    end)

    {:ok, application} =
      Applications.create_application(%{"name" => "task3 app", "enabled" => true})

    %{application: application}
  end

  test "registers the server with defaults, assigns the app, prints the ssak_ secret",
       %{application: application} do
    Mix.Task.rerun(@task, ["--app-id", application.id])

    assert_received {:mix_shell, :info, ["stream_server_id: " <> server_id]}
    assert_received {:mix_shell, :info, ["api_key:          " <> secret_line]}
    assert_received {:mix_shell, :info, ["Next: save the api_key" <> _]}

    [secret | _] = String.split(secret_line, " ", trim: true)
    assert String.starts_with?(secret, "ssak_")

    server = StreamServers.get_stream_server!(server_id)
    assert server.host == "localhost:4443"
    assert server.country == "us"
    assert server.cert_hash == nil

    assert StreamServers.assigned_to_application?(server_id, application.id)

    [key] = StreamServers.list_stream_server_api_keys(server_id)
    assert key.enabled == true
    assert key.prefix == secret |> String.split("_") |> Enum.take(2) |> Enum.join("_")
  end

  test "honors --host, --country, and --cert-hash; json output is a single object",
       %{application: application} do
    Mix.Task.rerun(@task, [
      "--app-id",
      application.id,
      "--host",
      "media.example.com:443",
      "--country",
      "de",
      "--cert-hash",
      "abc123",
      "--output-format",
      "json"
    ])

    assert_received {:mix_shell, :info, [json]}
    refute_received {:mix_shell, :info, [_]}

    %{"stream_server_id" => server_id, "api_key" => "ssak_" <> _} = Jason.decode!(json)

    server = StreamServers.get_stream_server!(server_id)
    assert server.host == "media.example.com:443"
    assert server.country == "de"
    assert server.cert_hash == "abc123"
  end

  test "fails on an invalid country and creates no server", %{application: application} do
    assert_raise Mix.Error, fn ->
      Mix.Task.rerun(@task, ["--app-id", application.id, "--country", "xx"])
    end

    assert StreamServers.list_stream_servers() == []
  end

  test "fails without --app-id", %{application: _application} do
    assert_raise Mix.Error, ~r/--app-id/, fn -> Mix.Task.rerun(@task, []) end
  end
end
