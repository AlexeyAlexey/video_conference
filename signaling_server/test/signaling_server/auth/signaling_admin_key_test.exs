defmodule SignalingServer.Auth.SignalingAdminKeyTest do
  use ExUnit.Case, async: false

  alias SignalingServer.Auth.SignalingAdminKey

  @stub __MODULE__.Stub

  setup do
    Application.put_env(:signaling_server, :signaling_admin_req_opts,
      plug: {Req.Test, @stub},
      retry: false
    )

    on_exit(fn -> Application.delete_env(:signaling_server, :signaling_admin_req_opts) end)

    :ok
  end

  test "returns key and algorithm on 200 with complete body" do
    Req.Test.stub(@stub, fn conn ->
      conn = Plug.Conn.fetch_query_params(conn)

      assert conn.query_params["public_key_id"] == "key-1"

      assert Plug.Conn.get_req_header(conn, "x-api-key") == [
               Application.fetch_env!(:signaling_server, :signaling_admin_api_key)
             ]

      Req.Test.json(conn, %{"key" => "PUBLIC_PEM", "algorithm" => "RS256"})
    end)

    assert {:ok, "PUBLIC_PEM", "RS256"} = SignalingAdminKey.fetch("key-1")
  end

  test "returns error on non-200 response" do
    Req.Test.stub(@stub, &Plug.Conn.send_resp(&1, 403, "forbidden"))

    assert {:error, "public key cannot be fetched"} = SignalingAdminKey.fetch("key-1")
  end

  test "returns error when key field is missing" do
    Req.Test.stub(@stub, &Req.Test.json(&1, %{"algorithm" => "RS256"}))

    assert {:error, "public key cannot be fetched"} = SignalingAdminKey.fetch("key-1")
  end

  test "returns error when algorithm field is missing" do
    Req.Test.stub(@stub, &Req.Test.json(&1, %{"key" => "PUBLIC_PEM"}))

    assert {:error, "public key cannot be fetched"} = SignalingAdminKey.fetch("key-1")
  end

  test "returns error when fields are not binaries" do
    Req.Test.stub(@stub, &Req.Test.json(&1, %{"key" => nil, "algorithm" => "RS256"}))

    assert {:error, "public key cannot be fetched"} = SignalingAdminKey.fetch("key-1")
  end
end
