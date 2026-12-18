defmodule SignalingServer.SignalingAdminAPITest do
  use ExUnit.Case, async: false

  alias SignalingServer.SignalingAdminAPI

  @stub __MODULE__.Stub

  setup do
    Application.put_env(:signaling_server, :signaling_admin_req_opts,
      plug: {Req.Test, @stub},
      retry: false
    )

    on_exit(fn -> Application.delete_env(:signaling_server, :signaling_admin_req_opts) end)

    :ok
  end

  test "requests the public-key path with public_key_id param and x-api-key header" do
    Req.Test.stub(@stub, fn conn ->
      conn = Plug.Conn.fetch_query_params(conn)

      assert conn.request_path ==
               "/signaling-server-admin/api/signaling-server/public-key"

      assert conn.query_params["public_key_id"] == "key-1"

      assert Plug.Conn.get_req_header(conn, "x-api-key") == [
               Application.fetch_env!(:signaling_server, :signaling_admin_api_key)
             ]

      Req.Test.json(conn, %{"key" => "PUBLIC_PEM", "algorithm" => "RS256"})
    end)

    assert {:ok, %{"key" => "PUBLIC_PEM", "algorithm" => "RS256"}} =
             SignalingAdminAPI.fetch_public_key("key-1")
  end

  test "returns error on non-200 response" do
    Req.Test.stub(@stub, &Plug.Conn.send_resp(&1, 403, "forbidden"))

    assert {:error, %{status: 403}} = SignalingAdminAPI.fetch_public_key("key-1")
  end
end
