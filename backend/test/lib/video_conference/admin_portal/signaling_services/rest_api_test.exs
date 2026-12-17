defmodule VideoConference.AdminPortal.SignalingServices.RestAPITest do
  use VideoConference.DataCase, async: false

  import Plug.Conn

  alias VideoConference.AdminPortal.SignalingServices.RestAPI

  defp stub(plug) do
    Application.put_env(:video_conference, :signaling_service_rest_api, plug: plug)

    on_exit(fn ->
      Application.delete_env(:video_conference, :signaling_service_rest_api)
    end)
  end

  defp echo_json_conn(conn, status \\ 200, body \\ ~s|{"uri":"wss://s.example.com/socket"}|) do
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

  test "shared_link_connection_credentials/3 posts the params with the X-API-Key" do
    stub(&echo_json_conn/1)

    params = %{
      country_code: "gb",
      shared_link_id: "link123",
      participant_id: 42
    }

    assert {:ok, %{"uri" => "wss://s.example.com/socket"}} =
             RestAPI.shared_link_connection_credentials(
               "https://signaling.example.com",
               "saak_secret_value",
               params
             )

    assert_received {:request, request}
    assert request.method == "POST"

    assert request.request_path ==
             "/signaling-server-admin/api/application/shared-link-connection-credentials"

    assert request.host == "signaling.example.com"
    assert request.x_api_key == ["saak_secret_value"]

    assert request.body == %{
             "country_code" => "gb",
             "shared_link_id" => "link123",
             "participant_id" => 42
           }
  end

  test "maps error statuses to {:error, status, body} without raising" do
    for {status, body} <- [
          {400, ~s|{"errors":{"detail":"Bad Request"}}|},
          {401, ~s|{"errors":{"detail":"Unauthorized"}}|},
          {422,
           ~s|{"errors":{"detail":"No signaling server available in \\"us\\"","country_code":"us"}}|}
        ] do
      stub(fn conn -> echo_json_conn(conn, status, body) end)

      assert {:error, ^status, %{"errors" => _}} =
               RestAPI.shared_link_connection_credentials(
                 "https://signaling.example.com",
                 "saak_secret_value",
                 %{country_code: "us", shared_link_id: "l", participant_id: 1}
               )
    end
  end

  test "maps transport errors to {:error, exception}" do
    assert {:error, %Req.TransportError{}} =
             RestAPI.shared_link_connection_credentials(
               "http://127.0.0.1:1",
               "saak_secret_value",
               %{country_code: "us", shared_link_id: "l", participant_id: 1}
             )
  end
end
