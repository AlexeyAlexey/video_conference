defmodule VideoConferenceWeb.SignalingServerAdminPortal.ApiKeyAuthTest do
  use VideoConferenceWeb.ConnCase, async: false

  import VideoConference.SignalingServerAdminPortalFixtures

  alias VideoConference.SignalingServerAdminPortal.Applications
  alias VideoConference.SignalingServerAdminPortal.SignalingServers
  alias VideoConferenceWeb.SignalingServerAdminPortal.ApiKeyAuth

  describe "call/2" do
    test "assigns {:signaling_server, key} for a valid sigak_ secret", %{conn: conn} do
      {key, secret} =
        signaling_server_api_key_with_secret_fixture(signaling_server_fixture())

      conn =
        conn
        |> put_req_header("x-api-key", secret)
        |> ApiKeyAuth.call([])

      refute conn.halted
      assert {:signaling_server, assigned} = conn.assigns.api_credential
      assert assigned.id == key.id
    end

    test "assigns {:application, key} for a valid saak_ secret", %{conn: conn} do
      {key, secret} = application_api_key_with_secret_fixture(application_fixture())

      conn =
        conn
        |> put_req_header("x-api-key", secret)
        |> ApiKeyAuth.call([])

      refute conn.halted
      assert {:application, assigned} = conn.assigns.api_credential
      assert assigned.id == key.id
    end

    test "rejects a wrong secret for a known saak_ prefix", %{conn: conn} do
      {key, _secret} = application_api_key_with_secret_fixture(application_fixture())

      conn =
        conn
        |> put_req_header("x-api-key", key.prefix <> "_wrongsecret")
        |> ApiKeyAuth.call([])

      assert conn.halted
      assert conn.status == 401
    end

    test "rejects a valid saak_ secret for a disabled credential", %{conn: conn} do
      {key, secret} = application_api_key_with_secret_fixture(application_fixture())

      {:ok, _key} = Applications.disable_api_key(key.id)

      conn =
        conn
        |> put_req_header("x-api-key", secret)
        |> ApiKeyAuth.call([])

      assert conn.halted
      assert conn.status == 401
      assert conn.assigns[:api_credential] == nil
    end

    test "rejects a valid saak_ secret whose application is disabled", %{conn: conn} do
      application = application_fixture()
      {_key, secret} = application_api_key_with_secret_fixture(application)
      {:ok, _application} = Applications.disable_application(application.id)

      conn =
        conn
        |> put_req_header("x-api-key", secret)
        |> ApiKeyAuth.call([])

      assert conn.halted
      assert conn.status == 401
      assert conn.assigns[:api_credential] == nil

      # Indistinguishable from an unknown prefix.
      assert json_response(conn, 401) == %{"errors" => %{"detail" => "Unauthorized"}}
    end

    test "rejects a saak_ secret whose prefix matches no stored credential", %{conn: conn} do
      conn =
        conn
        |> put_req_header("x-api-key", "saak_#{Ecto.UUID.generate()}_random")
        |> ApiKeyAuth.call([])

      assert conn.halted
      assert conn.status == 401
    end

    test "rejects a request without an X-API-Key header", %{conn: conn} do
      conn = ApiKeyAuth.call(conn, [])

      assert conn.halted
      assert json_response(conn, 401) == %{"errors" => %{"detail" => "Unauthorized"}}
    end

    test "rejects a request with duplicate X-API-Key headers", %{conn: conn} do
      {_key, secret} =
        signaling_server_api_key_with_secret_fixture(signaling_server_fixture())

      conn =
        conn
        |> put_req_header("x-api-key", secret)
        |> then(&%{&1 | req_headers: &1.req_headers ++ [{"x-api-key", secret}]})
        |> ApiKeyAuth.call([])

      assert conn.halted
      assert conn.status == 401
    end

    test "rejects a malformed secret" do
      for secret <- ["", "not-a-key", "sigak_not-a-uuid_random", "sigak_#{Ecto.UUID.generate()}"] do
        conn =
          Phoenix.ConnTest.build_conn()
          |> put_req_header("x-api-key", secret)
          |> ApiKeyAuth.call([])

        assert conn.halted
        assert conn.status == 401
        assert conn.assigns[:api_credential] == nil
      end
    end

    test "rejects a secret with an unrecognized env_prefix" do
      for env_prefix <- ["xyz", "ssak", "aak"] do
        conn =
          Phoenix.ConnTest.build_conn()
          |> put_req_header("x-api-key", "#{env_prefix}_#{Ecto.UUID.generate()}_random")
          |> ApiKeyAuth.call([])

        assert conn.halted
        assert conn.status == 401
      end
    end

    test "rejects a secret whose prefix matches no stored credential", %{conn: conn} do
      conn =
        conn
        |> put_req_header("x-api-key", "sigak_#{Ecto.UUID.generate()}_random")
        |> ApiKeyAuth.call([])

      assert conn.halted
      assert conn.status == 401
    end

    test "rejects a wrong secret for a known prefix", %{conn: conn} do
      {key, _secret} =
        signaling_server_api_key_with_secret_fixture(signaling_server_fixture())

      conn =
        conn
        |> put_req_header("x-api-key", key.prefix <> "_wrongsecret")
        |> ApiKeyAuth.call([])

      assert conn.halted
      assert conn.status == 401
    end

    test "rejects a valid secret for a disabled credential", %{conn: conn} do
      {key, secret} =
        signaling_server_api_key_with_secret_fixture(signaling_server_fixture())

      {:ok, _key} = SignalingServers.disable_signaling_server_api_key(key.id)

      conn =
        conn
        |> put_req_header("x-api-key", secret)
        |> ApiKeyAuth.call([])

      assert conn.halted
      assert conn.status == 401
      assert conn.assigns[:api_credential] == nil
    end

    test "every failure returns the same 401 body" do
      {key, _secret} =
        signaling_server_api_key_with_secret_fixture(signaling_server_fixture())

      bodies =
        for header <- [
              nil,
              "not-a-key",
              "sigak_#{Ecto.UUID.generate()}_random",
              key.prefix <> "_wrongsecret"
            ] do
          conn = Phoenix.ConnTest.build_conn()

          conn =
            if header,
              do: put_req_header(conn, "x-api-key", header),
              else: conn

          conn = ApiKeyAuth.call(conn, [])
          {conn.status, conn.resp_body}
        end

      assert Enum.uniq(bodies) == [{401, Jason.encode!(%{errors: %{detail: "Unauthorized"}})}]
    end
  end
end
