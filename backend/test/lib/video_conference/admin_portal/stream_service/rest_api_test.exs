defmodule VideoConference.AdminPortal.StreamService.RestAPITest do
  use VideoConference.DataCase, async: false

  import Plug.Conn

  alias VideoConference.AdminPortal.StreamService.RestAPI

  defp stub(plug) do
    Application.put_env(:video_conference, :stream_service_rest_api, plug: plug)

    on_exit(fn ->
      Application.delete_env(:video_conference, :stream_service_rest_api)
    end)
  end

  defp echo_conn(conn, status \\ 200, body \\ ~s|["us","gb"]|) do
    send(
      self(),
      {:request,
       %{
         method: conn.method,
         request_path: conn.request_path,
         query_string: conn.query_string,
         host: conn.host,
         x_api_key: get_req_header(conn, "x-api-key")
       }}
    )

    conn
    |> put_resp_content_type("application/json")
    |> send_resp(status, body)
  end

  defp echo_json_conn(conn, status \\ 200, body \\ ~s|{"key_id":"kid-1"}|) do
    {:ok, raw_body, conn} = read_body(conn)

    send(
      self(),
      {:request,
       %{
         method: conn.method,
         request_path: conn.request_path,
         host: conn.host,
         x_api_key: get_req_header(conn, "x-api-key"),
         body: Jason.decode!(raw_body)
       }}
    )

    conn
    |> put_resp_content_type("application/json")
    |> send_resp(status, body)
  end

  test "available_countries/2 calls the remote endpoint with the X-API-Key" do
    stub(&echo_conn/1)

    assert {:ok, ["us", "gb"]} =
             RestAPI.available_countries("https://stream.example.com", "aak_secret_value")

    assert_received {:request, request}
    assert request.method == "GET"

    assert request.request_path ==
             "/stream-server-admin/api/application/available-countries"

    assert request.host == "stream.example.com"
    assert request.x_api_key == ["aak_secret_value"]
  end

  test "connection_info/3 posts the keys list as a JSON body" do
    stub(
      &echo_json_conn(&1, 200, ~s|[{"key":"a","country_code":"us","url":"wss://s.example.com"}]|)
    )

    keys = [
      %{key: "link/video", country_code: "us"},
      %{key: "link/audio", country_code: "gb"}
    ]

    assert {:ok, [%{"country_code" => "us"} | _]} =
             RestAPI.connection_info(
               "https://stream.example.com",
               "aak_secret_value",
               keys
             )

    assert_received {:request, request}
    assert request.method == "POST"

    assert request.request_path ==
             "/stream-server-admin/api/application/connection-info"

    assert request.x_api_key == ["aak_secret_value"]

    assert request.body == %{
             "keys" => [
               %{"key" => "link/video", "country_code" => "us"},
               %{"key" => "link/audio", "country_code" => "gb"}
             ]
           }
  end

  test "connection_credentials/3 posts the params as a JSON body" do
    stub(
      &echo_json_conn(
        &1,
        200,
        ~s|[{"key":"conference/video/link123","country_code":"us","stream_type":"video","uri":"https://s.example.com?auth_token=t","token":"t"}]|
      )
    )

    params = %{
      keys: [
        %{key: "conference/video/link123", country_code: "us", stream_type: "video"},
        %{key: "conference/audio/link123", country_code: "us", stream_type: "audio"}
      ],
      participant_id: 42
    }

    assert {:ok, [%{"stream_type" => "video"} | _]} =
             RestAPI.connection_credentials(
               "https://stream.example.com",
               "aak_secret_value",
               params
             )

    assert_received {:request, request}
    assert request.method == "POST"

    assert request.request_path ==
             "/stream-server-admin/api/application/connection-credentials"

    assert request.x_api_key == ["aak_secret_value"]

    assert request.body == %{
             "keys" => [
               %{
                 "key" => "conference/video/link123",
                 "country_code" => "us",
                 "stream_type" => "video"
               },
               %{
                 "key" => "conference/audio/link123",
                 "country_code" => "us",
                 "stream_type" => "audio"
               }
             ],
             "participant_id" => 42
           }
  end

  test "maps error statuses to {:error, status, body} without raising" do
    for {status, body} <- [
          {400, ~s|{"errors":{"detail":"Bad Request"}}|},
          {401, ~s|{"errors":{"detail":"Unauthorized"}}|},
          {422, ~s|{"errors":{"detail":"No stream server available","country_codes":["xx"]}}|}
        ] do
      stub(fn conn -> echo_conn(conn, status, body) end)

      assert {:error, ^status, %{"errors" => _}} =
               RestAPI.available_countries("https://stream.example.com", "aak_secret_value")

      assert {:error, ^status, %{"errors" => _}} =
               RestAPI.connection_info("https://stream.example.com", "aak_secret_value", ["us"])

      assert {:error, ^status, %{"errors" => _}} =
               RestAPI.connection_credentials("https://stream.example.com", "aak_secret_value", %{
                 keys: [],
                 participant_id: 1
               })
    end
  end

  test "connection_credentials/3 returns {:error, exception} on transport failures" do
    assert {:error, %Req.TransportError{}} =
             RestAPI.connection_credentials("http://127.0.0.1:1", "aak_secret_value", %{
               keys: [],
               participant_id: 1
             })
  end

  describe "public-keys endpoints" do
    test "add_public_key/3 posts the params as a JSON body" do
      stub(&echo_json_conn/1)

      params = %{
        public_key: "-----BEGIN PUBLIC KEY-----\npub\n-----END PUBLIC KEY-----",
        algorithm: "RS256",
        enabled: false,
        name: "prod key",
        external_id: "ext-1"
      }

      assert {:ok, %{"key_id" => "kid-1"}} =
               RestAPI.add_public_key("https://stream.example.com", "aak_secret_value", params)

      assert_received {:request, request}
      assert request.method == "POST"

      assert request.request_path ==
               "/stream-server-admin/api/application/public-keys/add"

      assert request.host == "stream.example.com"
      assert request.x_api_key == ["aak_secret_value"]

      assert request.body == %{
               "public_key" => "-----BEGIN PUBLIC KEY-----\npub\n-----END PUBLIC KEY-----",
               "algorithm" => "RS256",
               "enabled" => false,
               "name" => "prod key",
               "external_id" => "ext-1"
             }
    end

    test "enable_public_key/3 posts the key_id" do
      stub(&echo_json_conn/1)

      assert {:ok, %{"key_id" => "kid-1"}} =
               RestAPI.enable_public_key(
                 "https://stream.example.com",
                 "aak_secret_value",
                 "kid-1"
               )

      assert_received {:request, request}
      assert request.method == "POST"

      assert request.request_path ==
               "/stream-server-admin/api/application/public-keys/enable"

      assert request.x_api_key == ["aak_secret_value"]
      assert request.body == %{"key_id" => "kid-1"}
    end

    test "disable_public_key/3 posts the key_id" do
      stub(&echo_json_conn/1)

      assert {:ok, %{"key_id" => "kid-1"}} =
               RestAPI.disable_public_key(
                 "https://stream.example.com",
                 "aak_secret_value",
                 "kid-1"
               )

      assert_received {:request, request}
      assert request.method == "POST"

      assert request.request_path ==
               "/stream-server-admin/api/application/public-keys/disable"

      assert request.body == %{"key_id" => "kid-1"}
    end

    test "remove_public_key/3 posts the key_id" do
      stub(&echo_json_conn/1)

      assert {:ok, %{"key_id" => "kid-1"}} =
               RestAPI.remove_public_key(
                 "https://stream.example.com",
                 "aak_secret_value",
                 "kid-1"
               )

      assert_received {:request, request}
      assert request.method == "POST"

      assert request.request_path ==
               "/stream-server-admin/api/application/public-keys/remove"

      assert request.body == %{"key_id" => "kid-1"}
    end

    test "get_public_key/3 gets the remote key record" do
      stub(&echo_conn(&1, 200, ~s|{"key_id":"kid-1","algorithm":"RS256","enabled":true}|))

      assert {:ok, %{"enabled" => true}} =
               RestAPI.get_public_key(
                 "https://stream.example.com",
                 "aak_secret_value",
                 "kid-1"
               )

      assert_received {:request, request}
      assert request.method == "GET"

      assert request.request_path ==
               "/stream-server-admin/api/application/public-keys/get"

      assert request.query_string == "key_id=kid-1"
      assert request.x_api_key == ["aak_secret_value"]
    end

    test "maps error statuses to {:error, status, body} without raising" do
      for {status, body} <- [
            {401, ~s|{"errors":{"detail":"Unauthorized"}}|},
            {404, ~s|{"errors":{"detail":"Not Found"}}|}
          ] do
        stub(fn conn -> echo_json_conn(conn, status, body) end)

        assert {:error, ^status, %{"errors" => _}} =
                 RestAPI.add_public_key("https://stream.example.com", "aak_secret_value", %{})

        assert {:error, ^status, %{"errors" => _}} =
                 RestAPI.enable_public_key("https://stream.example.com", "aak_secret_value", "k")

        assert {:error, ^status, %{"errors" => _}} =
                 RestAPI.disable_public_key("https://stream.example.com", "aak_secret_value", "k")

        assert {:error, ^status, %{"errors" => _}} =
                 RestAPI.remove_public_key("https://stream.example.com", "aak_secret_value", "k")
      end

      stub(fn conn -> echo_conn(conn, 404, ~s|{"errors":{"detail":"Not Found"}}|) end)

      assert {:error, 404, %{"errors" => _}} =
               RestAPI.get_public_key("https://stream.example.com", "aak_secret_value", "k")
    end
  end
end
