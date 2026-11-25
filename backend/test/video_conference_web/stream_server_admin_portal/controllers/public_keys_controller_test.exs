defmodule VideoConferenceWeb.StreamServerAdminPortal.Applications.PublicKeysControllerTest do
  use VideoConferenceWeb.ConnCase, async: false

  import VideoConference.StreamServerAdminPortalFixtures

  alias VideoConference.StreamServerAdminPortal.Applications

  alias VideoConference.StreamServerAdminPortal.Applications.{
    StreamServerPublicKeyWasAdded,
    StreamServerPublicKeyWasDisabled,
    StreamServerPublicKeyWasEnabled,
    StreamServerPublicKeyWasRemoved
  }

  alias VideoConference.StreamServerAdminPortal.EventStore

  @path "/stream-server-admin/api/application/public-keys"

  defp index_request(conn, secret) do
    conn
    |> put_req_header("x-api-key", secret)
    |> get(@path)
  end

  defp request(conn, secret, op, params) do
    conn
    |> put_req_header("x-api-key", secret)
    |> post(@path <> "/" <> op, params)
  end

  defp application_with_secret do
    application = application_fixture()
    {_key, secret} = api_key_with_secret_fixture(application)
    {application, secret}
  end

  defp valid_add_params(attrs \\ %{}) do
    Enum.into(attrs, %{
      "public_key" => valid_public_key_pem(),
      "algorithm" => "ES256",
      "enabled" => true,
      "external_id" => Ecto.UUID.generate()
    })
  end

  describe "GET /stream-server-admin/api/application/public-keys" do
    test "lists only the application's live keys", %{conn: conn} do
      {application, secret} = application_with_secret()
      key = stream_server_public_key_fixture(application, %{"name" => "a-key"})

      removed = stream_server_public_key_fixture(application, %{"name" => "removed"})
      {:ok, _} = Applications.remove_stream_server_public_key(removed)

      _foreign = stream_server_public_key_fixture(application_fixture())

      conn = index_request(conn, secret)

      assert json_response(conn, 200) == [
               %{
                 "key_id" => key.id,
                 "key" => key.key,
                 "name" => "a-key",
                 "description" => key.description,
                 "algorithm" => "RS256",
                 "external_id" => nil,
                 "enabled" => true
               }
             ]
    end

    test "returns [] when the application has no keys", %{conn: conn} do
      {_application, secret} = application_with_secret()
      _other = stream_server_public_key_fixture(application_fixture())

      conn = index_request(conn, secret)

      assert json_response(conn, 200) == []
    end

    test "rejects a valid stream server (ssak_) credential", %{conn: conn} do
      {_key, ssak_secret} = stream_server_api_key_with_secret_fixture(stream_server_fixture())

      conn = index_request(conn, ssak_secret)

      assert json_response(conn, 401) == %{"errors" => %{"detail" => "Unauthorized"}}
    end

    test "rejects a credential on a disabled application", %{conn: conn} do
      {application, secret} = application_with_secret()
      {:ok, _} = Applications.disable_application(application.id)

      conn = index_request(conn, secret)

      assert json_response(conn, 401) == %{"errors" => %{"detail" => "Unauthorized"}}
    end
  end

  describe "POST /stream-server-admin/api/application/public-keys/add" do
    test "creates a key and returns its key_id", %{conn: conn} do
      {application, secret} = application_with_secret()
      external_id = Ecto.UUID.generate()

      conn =
        request(conn, secret, "add", %{
          "public_key" => valid_public_key_pem(),
          "algorithm" => "ES256",
          "enabled" => false,
          "external_id" => external_id,
          "name" => "my key",
          "description" => "desc"
        })

      assert %{"key_id" => key_id} = json_response(conn, 200)

      assert {:ok, key} = Applications.get_stream_server_public_key(application.id, key_id)
      assert key.key == valid_public_key_pem()
      assert key.algorithm == "ES256"
      assert key.enabled == false
      assert key.external_id == external_id
      assert key.name == "my key"
      assert key.description == "desc"
    end

    test "is idempotent on external_id and appends no second event", %{conn: conn} do
      {_application, secret} = application_with_secret()
      params = valid_add_params()

      first = request(conn, secret, "add", params)
      assert %{"key_id" => key_id} = json_response(first, 200)

      second =
        Phoenix.ConnTest.build_conn()
        |> request(secret, "add", Map.put(params, "public_key", "different material"))

      assert json_response(second, 200) == %{"key_id" => key_id}

      assert [single] = EventStore.get_events([inspect(StreamServerPublicKeyWasAdded)], 0)
      assert single.stream_id == key_id
    end

    test "creates a new key when the external_id's previous key was removed", %{conn: conn} do
      {application, secret} = application_with_secret()
      params = valid_add_params()

      first = request(conn, secret, "add", params)
      assert %{"key_id" => key_id} = json_response(first, 200)

      {:ok, key} = Applications.get_stream_server_public_key(application.id, key_id)
      {:ok, _} = Applications.remove_stream_server_public_key(key)

      second =
        Phoenix.ConnTest.build_conn()
        |> request(secret, "add", params)

      assert %{"key_id" => new_key_id} = json_response(second, 200)
      assert new_key_id != key_id
    end

    test "never lets params set the owning application", %{conn: conn} do
      {application, secret} = application_with_secret()
      other = application_fixture()

      conn =
        request(
          conn,
          secret,
          "add",
          Map.put(valid_add_params(), "application_id", other.id)
        )

      assert %{"key_id" => key_id} = json_response(conn, 200)
      assert {:error, :not_found} = Applications.get_stream_server_public_key(other.id, key_id)

      assert {:ok, _key} = Applications.get_stream_server_public_key(application.id, key_id)
    end

    test "rejects missing, malformed, and invalid params" do
      {_application, secret} = application_with_secret()
      valid = valid_add_params()

      for params <- [
            %{},
            Map.delete(valid, "public_key"),
            Map.delete(valid, "algorithm"),
            Map.delete(valid, "enabled"),
            Map.delete(valid, "external_id"),
            Map.put(valid, "public_key", ""),
            Map.put(valid, "public_key", 123),
            Map.put(valid, "algorithm", "HS256"),
            Map.put(valid, "enabled", "yes"),
            Map.put(valid, "enabled", nil),
            Map.put(valid, "external_id", "not-a-uuid"),
            Map.put(valid, "name", 123)
          ] do
        conn =
          Phoenix.ConnTest.build_conn()
          |> request(secret, "add", params)

        assert %{"errors" => %{"detail" => detail}} = json_response(conn, 400),
               "expected 400 for #{inspect(params)}"

        assert is_binary(detail)
      end
    end
  end

  describe "POST /stream-server-admin/api/application/public-keys/enable" do
    test "enables a disabled key and appends the event", %{conn: conn} do
      {application, secret} = application_with_secret()
      key = stream_server_public_key_fixture(application)
      {:ok, _} = Applications.disable_stream_server_public_key(key.id)

      conn = request(conn, secret, "enable", %{"key_id" => key.id})

      assert json_response(conn, 200) == %{"key_id" => key.id}
      assert Applications.get_stream_server_public_key!(key.id).enabled == true

      assert [stored] =
               EventStore.get_events([inspect(StreamServerPublicKeyWasEnabled)], 0)

      assert stored.payload.lock_version == 3
    end

    test "enabling an already-enabled key still returns 200", %{conn: conn} do
      {application, secret} = application_with_secret()
      key = stream_server_public_key_fixture(application)
      assert key.enabled == true

      conn = request(conn, secret, "enable", %{"key_id" => key.id})

      assert json_response(conn, 200) == %{"key_id" => key.id}

      assert [stored] =
               EventStore.get_events([inspect(StreamServerPublicKeyWasEnabled)], 0)

      assert stored.payload.lock_version == 1
    end
  end

  describe "POST /stream-server-admin/api/application/public-keys/disable" do
    test "disables a key and appends the event", %{conn: conn} do
      {application, secret} = application_with_secret()
      key = stream_server_public_key_fixture(application)

      conn = request(conn, secret, "disable", %{"key_id" => key.id})

      assert json_response(conn, 200) == %{"key_id" => key.id}
      assert Applications.get_stream_server_public_key!(key.id).enabled == false

      assert [stored] =
               EventStore.get_events([inspect(StreamServerPublicKeyWasDisabled)], 0)

      assert stored.payload.lock_version == 2
    end

    test "disabling an already-disabled key still returns 200", %{conn: conn} do
      {application, secret} = application_with_secret()
      key = stream_server_public_key_fixture(application)
      {:ok, _} = Applications.disable_stream_server_public_key(key.id)

      conn = request(conn, secret, "disable", %{"key_id" => key.id})

      assert json_response(conn, 200) == %{"key_id" => key.id}
      assert Applications.get_stream_server_public_key!(key.id).enabled == false
    end
  end

  describe "POST /stream-server-admin/api/application/public-keys/remove" do
    test "removes the key and appends the event", %{conn: conn} do
      {application, secret} = application_with_secret()
      key = stream_server_public_key_fixture(application)

      conn = request(conn, secret, "remove", %{"key_id" => key.id})

      assert json_response(conn, 200) == %{"key_id" => key.id}

      assert Applications.get_stream_server_public_key(application.id, key.id) ==
               {:error, :not_found}

      assert [stored] =
               EventStore.get_events([inspect(StreamServerPublicKeyWasRemoved)], 0)

      assert stored.payload.lock_version == 2
      assert stored.stream_id == key.id
    end

    test "returns 404 for an already-removed key", %{conn: conn} do
      {application, secret} = application_with_secret()
      key = stream_server_public_key_fixture(application)
      {:ok, _} = Applications.remove_stream_server_public_key(key)

      conn = request(conn, secret, "remove", %{"key_id" => key.id})

      assert json_response(conn, 404) == %{"errors" => %{"detail" => "Not Found"}}
    end
  end

  describe "GET /stream-server-admin/api/application/public-keys/get" do
    test "returns the public key record", %{conn: conn} do
      {application, secret} = application_with_secret()
      key = stream_server_public_key_fixture(application)

      conn =
        conn
        |> put_req_header("x-api-key", secret)
        |> get(@path <> "/get", %{"key_id" => key.id})

      assert json_response(conn, 200) == %{
               "key_id" => key.id,
               "key" => key.key,
               "name" => key.name,
               "description" => key.description,
               "algorithm" => key.algorithm,
               "external_id" => key.external_id,
               "enabled" => key.enabled
             }
    end

    test "returns enabled false for a disabled key", %{conn: conn} do
      {application, secret} = application_with_secret()
      key = stream_server_public_key_fixture(application)
      {:ok, _} = Applications.disable_stream_server_public_key(key.id)

      conn =
        conn
        |> put_req_header("x-api-key", secret)
        |> get(@path <> "/get", %{"key_id" => key.id})

      assert json_response(conn, 200)["enabled"] == false
    end

    test "returns 404 for an unknown, removed, or foreign key_id", %{conn: _conn} do
      {application, secret} = application_with_secret()
      foreign = stream_server_public_key_fixture(application_fixture())

      removed = stream_server_public_key_fixture(application)
      {:ok, _} = Applications.remove_stream_server_public_key(removed)

      for key_id <- [Ecto.UUID.generate(), removed.id, foreign.id] do
        conn =
          Phoenix.ConnTest.build_conn()
          |> put_req_header("x-api-key", secret)
          |> get(@path <> "/get", %{"key_id" => key_id})

        assert json_response(conn, 404) == %{"errors" => %{"detail" => "Not Found"}},
               "expected 404 for #{key_id}"
      end
    end

    test "returns 400 for a missing or malformed key_id", %{conn: _conn} do
      {_application, secret} = application_with_secret()

      for params <- [%{}, %{"key_id" => "not-a-uuid"}] do
        conn =
          Phoenix.ConnTest.build_conn()
          |> put_req_header("x-api-key", secret)
          |> get(@path <> "/get", params)

        assert json_response(conn, 400) == %{"errors" => %{"detail" => "Bad Request"}}
      end
    end

    test "rejects a valid stream server (ssak_) credential", %{conn: conn} do
      {_key, ssak_secret} = stream_server_api_key_with_secret_fixture(stream_server_fixture())
      key = stream_server_public_key_fixture(application_fixture())

      conn =
        conn
        |> put_req_header("x-api-key", ssak_secret)
        |> get(@path <> "/get", %{"key_id" => key.id})

      assert json_response(conn, 401) == %{"errors" => %{"detail" => "Unauthorized"}}
    end
  end

  describe "POST /stream-server-admin/api/application/public-keys/rename" do
    test "renames the key", %{conn: conn} do
      {application, secret} = application_with_secret()
      key = stream_server_public_key_fixture(application)

      conn = request(conn, secret, "rename", %{"key_id" => key.id, "name" => "renamed"})

      assert json_response(conn, 200) == %{"key_id" => key.id}
      assert Applications.get_stream_server_public_key!(key.id).name == "renamed"
    end

    test "an empty name clears the field to null", %{conn: conn} do
      {application, secret} = application_with_secret()
      key = stream_server_public_key_fixture(application)

      conn = request(conn, secret, "rename", %{"key_id" => key.id, "name" => ""})

      assert json_response(conn, 200) == %{"key_id" => key.id}
      assert Applications.get_stream_server_public_key!(key.id).name == nil
    end

    test "rejects a missing or non-string name", %{conn: _conn} do
      {application, secret} = application_with_secret()
      key = stream_server_public_key_fixture(application)

      for params <- [
            %{"key_id" => key.id},
            %{"key_id" => key.id, "name" => 123}
          ] do
        conn =
          Phoenix.ConnTest.build_conn()
          |> request(secret, "rename", params)

        assert json_response(conn, 400)
      end
    end
  end

  describe "POST /stream-server-admin/api/application/public-keys/change-description" do
    test "updates the description", %{conn: conn} do
      {application, secret} = application_with_secret()
      key = stream_server_public_key_fixture(application)

      conn =
        request(conn, secret, "change-description", %{
          "key_id" => key.id,
          "description" => "new desc"
        })

      assert json_response(conn, 200) == %{"key_id" => key.id}
      assert Applications.get_stream_server_public_key!(key.id).description == "new desc"
    end

    test "an empty description clears the field to null", %{conn: conn} do
      {application, secret} = application_with_secret()

      key =
        stream_server_public_key_fixture(application, %{"description" => "old desc"})

      conn =
        request(conn, secret, "change-description", %{
          "key_id" => key.id,
          "description" => ""
        })

      assert json_response(conn, 200) == %{"key_id" => key.id}
      assert Applications.get_stream_server_public_key!(key.id).description == nil
    end

    test "rejects a missing description", %{conn: conn} do
      {application, secret} = application_with_secret()
      key = stream_server_public_key_fixture(application)

      conn = request(conn, secret, "change-description", %{"key_id" => key.id})

      assert json_response(conn, 400)
    end
  end

  describe "key_id resolution" do
    test "returns 404 for an unknown key_id", %{conn: conn} do
      {_application, secret} = application_with_secret()

      conn = request(conn, secret, "enable", %{"key_id" => Ecto.UUID.generate()})

      assert json_response(conn, 404) == %{"errors" => %{"detail" => "Not Found"}}
    end

    test "returns 404 for a key owned by another application", %{conn: conn} do
      {_application, secret} = application_with_secret()
      foreign = stream_server_public_key_fixture(application_fixture())

      conn = request(conn, secret, "enable", %{"key_id" => foreign.id})

      assert json_response(conn, 404) == %{"errors" => %{"detail" => "Not Found"}}
      assert Applications.get_stream_server_public_key!(foreign.id).enabled == true
    end

    test "returns 400 for a missing or malformed key_id", %{conn: _conn} do
      {_application, secret} = application_with_secret()

      for params <- [%{}, %{"key_id" => "not-a-uuid"}, %{"key_id" => 123}] do
        conn =
          Phoenix.ConnTest.build_conn()
          |> request(secret, "enable", params)

        assert json_response(conn, 400) == %{"errors" => %{"detail" => "Bad Request"}}
      end
    end

    test "rejects a valid stream server (ssak_) credential", %{conn: conn} do
      {_key, ssak_secret} = stream_server_api_key_with_secret_fixture(stream_server_fixture())
      key = stream_server_public_key_fixture(application_fixture())

      conn = request(conn, ssak_secret, "enable", %{"key_id" => key.id})

      assert json_response(conn, 401) == %{"errors" => %{"detail" => "Unauthorized"}}
      assert Applications.get_stream_server_public_key!(key.id).enabled == true
    end

    test "rejects a credential on a disabled application", %{conn: conn} do
      {application, secret} = application_with_secret()
      key = stream_server_public_key_fixture(application)
      {:ok, _} = Applications.disable_application(application.id)

      conn = request(conn, secret, "enable", %{"key_id" => key.id})

      assert json_response(conn, 401) == %{"errors" => %{"detail" => "Unauthorized"}}
    end

    test "rejects a request without an X-API-Key header", %{conn: conn} do
      conn = post(conn, @path <> "/enable", %{"key_id" => Ecto.UUID.generate()})

      assert json_response(conn, 401) == %{"errors" => %{"detail" => "Unauthorized"}}
    end
  end
end
