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

  test "connection_info/3 sends repeated country_codes params" do
    stub(&echo_conn(&1, 200, ~s|[{"country_code":"us","url":"wss://s.example.com"}]|))

    assert {:ok, [%{"country_code" => "us"} | _]} =
             RestAPI.connection_info(
               "https://stream.example.com",
               "aak_secret_value",
               ["us", "gb"]
             )

    assert_received {:request, request}
    assert request.method == "GET"

    assert request.request_path ==
             "/stream-server-admin/api/application/connection-info"

    assert request.query_string == "country_codes=us&country_codes=gb"
    assert request.x_api_key == ["aak_secret_value"]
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
    end
  end
end
