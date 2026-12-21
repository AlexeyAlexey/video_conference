defmodule VideoConferenceWeb.SignalingServerAdminPortal.Public.PublicKeyControllerTest do
  use VideoConferenceWeb.ConnCase, async: false

  import VideoConference.SignalingServerAdminPortalFixtures

  alias VideoConference.SignalingServerAdminPortal.SigningKeys

  @path "/signaling-server-admin/api/public/signaling-server/public-key"

  defp request(conn, params) do
    get(conn, @path, params)
  end

  describe "GET /signaling-server-admin/api/public/signaling-server/public-key" do
    test "returns the signing key's public key material", %{conn: conn} do
      signing_key = signing_key_fixture()

      conn = request(conn, %{"id" => signing_key.id})

      assert json_response(conn, 200) == %{
               "id" => signing_key.id,
               "key" => signing_key.public_key,
               "algorithm" => signing_key.algorithm
             }
    end

    test "ignores a bogus X-API-Key header", %{conn: conn} do
      signing_key = signing_key_fixture()

      conn =
        conn
        |> put_req_header("x-api-key", "sigak_#{Ecto.UUID.generate()}_bogus")
        |> get(@path, %{"id" => signing_key.id})

      assert json_response(conn, 200)["id"] == signing_key.id
    end

    test "ignores a stale application_id param", %{conn: conn} do
      signing_key = signing_key_fixture()

      conn =
        request(conn, %{
          "application_id" => application_fixture().id,
          "id" => signing_key.id
        })

      assert json_response(conn, 200)["id"] == signing_key.id
    end

    test "rejects malformed or missing id" do
      signing_key = signing_key_fixture()

      for params <- [
            %{"id" => "not-a-uuid"},
            %{"application_id" => signing_key.id},
            %{}
          ] do
        conn =
          Phoenix.ConnTest.build_conn()
          |> request(params)

        assert json_response(conn, 400)
      end
    end

    test "returns 404 for an unknown public key id", %{conn: conn} do
      conn = request(conn, %{"id" => Ecto.UUID.generate()})

      assert json_response(conn, 404) == %{"errors" => %{"detail" => "Not Found"}}
    end

    test "returns 404 for a disabled signing key", %{conn: conn} do
      {:ok, key} = SigningKeys.disable_signing_key(signing_key_fixture())

      conn = request(conn, %{"id" => key.id})

      assert json_response(conn, 404)
    end

    test "returns 404 for a deleted signing key", %{conn: conn} do
      {:ok, key} = SigningKeys.delete_signing_key(signing_key_fixture())

      conn = request(conn, %{"id" => key.id})

      assert json_response(conn, 404)
    end
  end
end
