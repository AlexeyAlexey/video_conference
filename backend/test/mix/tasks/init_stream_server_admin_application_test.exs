defmodule Mix.Tasks.Init.StreamServerAdmin.ApplicationTest do
  use VideoConference.DataCase, async: false

  alias VideoConference.StreamServerAdminPortal.Applications

  @task "init.stream_server_admin.application"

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

  test "creates an enabled application and enabled aak_ key, printing both" do
    Mix.Task.rerun(@task, ["--name", "init test app"])

    assert_received {:mix_shell, :info, ["application_id: " <> app_id]}
    assert_received {:mix_shell, :info, ["api_key:        " <> secret_line]}
    assert_received {:mix_shell, :info, ["Next: mix init.admin.stream_service " <> next_args]}

    [secret | _] = String.split(secret_line, " ", trim: true)
    assert String.starts_with?(secret, "aak_")
    assert next_args =~ app_id
    assert next_args =~ secret

    application = Applications.get_application!(app_id)
    assert application.name == "init test app"
    assert application.enabled == true

    [key] = Applications.list_api_keys(app_id)
    assert key.enabled == true
    assert key.prefix == secret |> String.split("_") |> Enum.take(2) |> Enum.join("_")
  end

  test "json output emits a single parseable object" do
    Mix.Task.rerun(@task, ["--output-format", "json"])

    assert_received {:mix_shell, :info, [json]}
    refute_received {:mix_shell, :info, [_]}

    %{"application_id" => app_id, "api_key" => "aak_" <> _} = Jason.decode!(json)
    assert Applications.get_application!(app_id).enabled == true
  end

  test "fails on an unknown output format without writing" do
    assert_raise Mix.Error, ~r/--output-format/, fn ->
      Mix.Task.rerun(@task, ["--output-format", "yaml"])
    end
  end
end
