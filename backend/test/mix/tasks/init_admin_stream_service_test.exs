defmodule Mix.Tasks.Init.Admin.StreamServiceTest do
  use VideoConference.DataCase, async: false

  alias VideoConference.AdminPortal.StreamService
  alias VideoConference.AdminPortal.StreamService.StreamServiceApp

  @task "init.admin.stream_service"

  setup do
    shell = Mix.shell()
    level = Logger.level()
    Mix.shell(Mix.Shell.Process)

    on_exit(fn ->
      Mix.shell(shell)
      Logger.configure(level: level)
    end)

    :ok
  end

  test "creates a self+enabled app and an enabled aak_ key" do
    app_id = Ecto.UUID.generate()
    secret = "aak_#{Ecto.UUID.generate()}_secret"

    Mix.Task.rerun(@task, ["--app-id", app_id, "--api-key", secret])

    assert_received {:mix_shell, :info, ["app_id: " <> ^app_id]}
    assert_received {:mix_shell, :info, ["host:   http://localhost:4000"]}

    assert_received {:mix_shell, :info,
                     ["Next:   mix init.stream_server_admin.stream_server " <> _]}

    app = StreamService.get_app!(app_id)
    assert %StreamServiceApp{self: true, enabled: true, host: "http://localhost:4000"} = app

    [api_key] = StreamService.list_api_keys(app_id)
    assert api_key.enabled == true
    assert {:ok, ^secret} = StreamService.decrypt_api_key(api_key)
  end

  test "honors the --host override" do
    app_id = Ecto.UUID.generate()

    Mix.Task.rerun(@task, [
      "--app-id",
      app_id,
      "--api-key",
      "aak_x_y",
      "--host",
      "https://stream.example.com",
      "--output-format",
      "json"
    ])

    assert_received {:mix_shell, :info, [json]}

    assert %{"app_id" => ^app_id, "host" => "https://stream.example.com"} =
             Jason.decode!(json)

    assert %StreamServiceApp{host: "https://stream.example.com"} =
             StreamService.get_app!(app_id)
  end

  test "fails without --app-id or --api-key and creates no records" do
    assert_raise Mix.Error, ~r/--app-id/, fn -> Mix.Task.rerun(@task, []) end

    assert_raise Mix.Error, ~r/--api-key/, fn ->
      Mix.Task.rerun(@task, ["--app-id", Ecto.UUID.generate()])
    end

    assert StreamService.list_apps() == []
  end
end
