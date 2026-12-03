defmodule Mix.Tasks.Init.Admin.SigningKeyTest do
  use VideoConference.DataCase, async: false

  import Plug.Conn

  import VideoConference.StreamServiceFixtures,
    except: [self_app_fixture: 0, self_app_fixture: 1, stub_remote: 1]

  alias VideoConference.AdminPortal.StreamService

  @task "init.admin.signing_key"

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

  defp stub_remote(plug) do
    Application.put_env(:video_conference, :stream_service_rest_api, plug: plug)

    on_exit(fn ->
      Application.delete_env(:video_conference, :stream_service_rest_api)
    end)
  end

  defp echo_remote(
         conn,
         status \\ 200,
         body \\ ~s|{"key_id":"11111111-1111-1111-1111-111111111111"}|
       ) do
    {:ok, raw_body, conn} = read_body(conn)

    send(
      self(),
      {:remote_request,
       %{
         method: conn.method,
         request_path: conn.request_path,
         x_api_key: get_req_header(conn, "x-api-key"),
         body: if(raw_body == "", do: nil, else: Jason.decode!(raw_body))
       }}
    )

    conn
    |> put_resp_content_type("application/json")
    |> send_resp(status, body)
  end

  defp self_app_fixture(attrs \\ %{}) do
    app = enabled_app_fixture(attrs)
    {:ok, app} = StreamService.mark_app_self(app)
    app
  end

  test "publishes and enables the unpublished signing key; json prints the key_id" do
    app = self_app_fixture()
    api_key_fixture(app, %{"api_key" => "aak_init_secret"})
    key = signing_key_fixture(app, %{"key_id" => nil, "enabled" => false})
    remote_key_id = Ecto.UUID.generate()

    stub_remote(fn conn -> echo_remote(conn, 200, Jason.encode!(%{key_id: remote_key_id})) end)

    Mix.Task.rerun(@task, ["--output-format", "json"])

    assert_received {:mix_shell, :info, [json]}
    assert %{"key_id" => ^remote_key_id} = Jason.decode!(json)

    published = StreamService.get_signing_key!(key.id)
    assert published.key_id == remote_key_id
    assert published.enabled == true

    assert_received {:remote_request, add}
    assert add.request_path == "/stream-server-admin/api/application/public-keys/add"
    assert add.x_api_key == ["aak_init_secret"]
    assert add.body["public_key"] == key.public_key
    assert add.body["external_id"] == key.id

    assert_received {:remote_request, enable}
    assert enable.request_path == "/stream-server-admin/api/application/public-keys/enable"
    assert enable.body == %{"key_id" => remote_key_id}
  end

  test "updates the app host first when --host differs" do
    app = self_app_fixture()
    api_key_fixture(app)
    signing_key_fixture(app, %{"key_id" => nil, "enabled" => false})

    stub_remote(&echo_remote/1)

    Mix.Task.rerun(@task, ["--host", "http://backend.example.com:4000"])

    assert StreamService.get_app!(app.id).host == "http://backend.example.com:4000"
  end

  test "fails when no app is marked self" do
    stub_remote(&echo_remote/1)

    assert_raise Mix.Error, ~r/no stream service app is marked self/, fn ->
      Mix.Task.rerun(@task, [])
    end
  end

  test "fails when the self app has no unpublished signing key" do
    app = self_app_fixture()
    api_key_fixture(app)
    _published = signing_key_fixture(app)

    stub_remote(&echo_remote/1)

    assert_raise Mix.Error, ~r/no unpublished signing key/, fn ->
      Mix.Task.rerun(@task, [])
    end
  end

  test "fails on remote error and leaves the key unpublished and disabled" do
    app = self_app_fixture()
    api_key_fixture(app)
    key = signing_key_fixture(app, %{"key_id" => nil, "enabled" => false})

    stub_remote(fn conn -> echo_remote(conn, 401, ~s|{"errors":{"detail":"Unauthorized"}}|) end)

    assert_raise Mix.Error, ~r/401/, fn -> Mix.Task.rerun(@task, []) end

    unchanged = StreamService.get_signing_key!(key.id)
    assert unchanged.key_id == nil
    assert unchanged.enabled == false
  end

  test "--key-id disambiguates among multiple unpublished keys" do
    app = self_app_fixture()
    api_key_fixture(app)

    first = signing_key_fixture(app, %{"key_id" => nil, "enabled" => false})
    _second = signing_key_fixture(app, %{"key_id" => nil, "enabled" => false})

    assert_raise Mix.Error, ~r/--key-id/, fn -> Mix.Task.rerun(@task, []) end

    stub_remote(&echo_remote/1)

    Mix.Task.rerun(@task, ["--key-id", first.id])

    assert_received {:mix_shell, :info, ["key_id: " <> remote_key_id]}
    assert StreamService.get_signing_key!(first.id).key_id == remote_key_id
    assert StreamService.get_signing_key!(first.id).enabled == true
  end

  test "a second run fails because the key is already published" do
    app = self_app_fixture()
    api_key_fixture(app)
    signing_key_fixture(app, %{"key_id" => nil, "enabled" => false})

    stub_remote(&echo_remote/1)

    Mix.Task.rerun(@task, [])

    assert_raise Mix.Error, ~r/no unpublished signing key/, fn ->
      Mix.Task.rerun(@task, [])
    end
  end
end
