defmodule VideoConferenceWeb.SignalingServerAdminPortal.PublicKeyControllerTest do
  use VideoConferenceWeb.ConnCase, async: false

  import VideoConference.SignalingServerAdminPortalFixtures

  alias VideoConference.SignalingServerAdminPortal.SignalingServers
  alias VideoConference.SignalingServerAdminPortal.SigningKeys

  @path "/signaling-server-admin/api/signaling-server/public-key"

  defp request(conn, secret, params) do
    conn
    |> put_req_header("x-api-key", secret)
    |> get(@path, params)
  end

  defp server_with_secret do
    {_api_key, secret} =
      signaling_server_api_key_with_secret_fixture(signaling_server_fixture())

    secret
  end

  describe "GET /signaling-server-admin/api/signaling-server/public-key" do
    test "returns the signing key's public key material", %{conn: conn} do
      secret = server_with_secret()
      signing_key = signing_key_fixture()

      conn = request(conn, secret, %{"public_key_id" => signing_key.id})

      assert json_response(conn, 200) == %{
               "public_key_id" => signing_key.id,
               "key" => signing_key.public_key,
               "algorithm" => signing_key.algorithm
             }
    end

    test "ignores a stale application_id param", %{conn: conn} do
      secret = server_with_secret()
      signing_key = signing_key_fixture()

      conn =
        request(conn, secret, %{
          "application_id" => application_fixture().id,
          "public_key_id" => signing_key.id
        })

      assert json_response(conn, 200)["public_key_id"] == signing_key.id
    end

    test "rejects a request without an X-API-Key header", %{conn: conn} do
      conn = get(conn, @path)

      assert json_response(conn, 401) == %{"errors" => %{"detail" => "Unauthorized"}}
    end

    test "rejects a wrong secret", %{conn: conn} do
      signing_key = signing_key_fixture()

      conn =
        request(conn, "sigak_#{Ecto.UUID.generate()}_bogus", %{
          "public_key_id" => signing_key.id
        })

      assert json_response(conn, 401)
    end

    test "rejects a disabled signaling server credential", %{conn: conn} do
      signaling_server = signaling_server_fixture()
      {api_key, secret} = signaling_server_api_key_with_secret_fixture(signaling_server)
      signing_key = signing_key_fixture()

      {:ok, key} = SignalingServers.disable_signaling_server_api_key(api_key.id)
      assert key.enabled == false

      conn = request(conn, secret, %{"public_key_id" => signing_key.id})

      assert json_response(conn, 401)
    end

    test "rejects a valid application (saak_) credential", %{conn: conn} do
      {_app_key, saak_secret} = application_api_key_with_secret_fixture(application_fixture())
      signing_key = signing_key_fixture()

      conn = request(conn, saak_secret, %{"public_key_id" => signing_key.id})

      assert json_response(conn, 401) == %{"errors" => %{"detail" => "Unauthorized"}}
    end

    test "rejects malformed or missing public_key_id" do
      secret = server_with_secret()
      signing_key = signing_key_fixture()

      for params <- [
            %{"public_key_id" => "not-a-uuid"},
            %{"application_id" => signing_key.id},
            %{}
          ] do
        conn =
          Phoenix.ConnTest.build_conn()
          |> request(secret, params)

        assert json_response(conn, 400)
      end
    end

    test "returns 404 for an unknown public key id", %{conn: conn} do
      secret = server_with_secret()

      conn = request(conn, secret, %{"public_key_id" => Ecto.UUID.generate()})

      assert json_response(conn, 404) == %{"errors" => %{"detail" => "Not Found"}}
    end

    test "returns 404 for a disabled signing key", %{conn: conn} do
      secret = server_with_secret()
      {:ok, key} = SigningKeys.disable_signing_key(signing_key_fixture())

      conn = request(conn, secret, %{"public_key_id" => key.id})

      assert json_response(conn, 404)
    end

    test "returns 404 for a deleted signing key", %{conn: conn} do
      secret = server_with_secret()
      {:ok, key} = SigningKeys.delete_signing_key(signing_key_fixture())

      conn = request(conn, secret, %{"public_key_id" => key.id})

      assert json_response(conn, 404)
    end
  end
end
