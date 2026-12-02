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

  test "creates a self+enabled app, an enabled aak_ key, and a disabled keyless signing key" do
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

    [signing_key] = StreamService.list_signing_keys(app_id)
    assert signing_key.enabled == false
    assert signing_key.key_id == nil
    assert signing_key.algorithm == "RS256"
    assert signing_key.public_key =~ "PUBLIC KEY"
    assert {:ok, private_pem} = StreamService.decrypt_signing_key(signing_key)
    assert private_pem =~ "PRIVATE KEY"
  end

  test "honors --host and --algorithm overrides" do
    app_id = Ecto.UUID.generate()

    Mix.Task.rerun(@task, [
      "--app-id",
      app_id,
      "--api-key",
      "aak_x_y",
      "--host",
      "https://stream.example.com",
      "--algorithm",
      "EdDSA",
      "--output-format",
      "json"
    ])

    assert_received {:mix_shell, :info, [json]}

    assert %{"app_id" => ^app_id, "host" => "https://stream.example.com"} =
             Jason.decode!(json)

    assert %StreamServiceApp{host: "https://stream.example.com"} =
             StreamService.get_app!(app_id)

    assert [%{algorithm: "EdDSA"}] = StreamService.list_signing_keys(app_id)
  end

  test "fails without --app-id or --api-key and creates no records" do
    assert_raise Mix.Error, ~r/--app-id/, fn -> Mix.Task.rerun(@task, []) end

    assert_raise Mix.Error, ~r/--api-key/, fn ->
      Mix.Task.rerun(@task, ["--app-id", Ecto.UUID.generate()])
    end

    assert StreamService.list_apps() == []
  end
end
