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

  defp echo_conn(conn, status, body) do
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

  defp echo_json_conn(conn, status, body) do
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
end
