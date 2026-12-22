defmodule SignalingServerWeb.UserSocketTest do
  use ExUnit.Case, async: false

  @moduletag :capture_log

  defp websocket_upgrade(path, port) do
    {:ok, socket} = :gen_tcp.connect({127, 0, 0, 1}, port, [:binary, active: false])

    request =
      Enum.join(
        [
          "GET #{path} HTTP/1.1",
          "Host: 127.0.0.1:#{port}",
          "Upgrade: websocket",
          "Connection: Upgrade",
          "Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==",
          "Sec-WebSocket-Version: 13",
          "Origin: https://frontend.example:8443",
          "\r\n"
        ],
        "\r\n"
      )

    :ok = :gen_tcp.send(socket, request)
    {:ok, response} = :gen_tcp.recv(socket, 0, 5000)
    hd(String.split(response, "\r\n"))
  end

  test "websocket upgrade accepts a foreign Origin header" do
    {:ok, server} =
      Bandit.start_link(
        plug: SignalingServerWeb.Endpoint,
        scheme: :http,
        ip: {127, 0, 0, 1},
        port: 0
      )

    {:ok, {_ip, port}} = ThousandIsland.listener_info(server)

    # Same handshake, two transports: the default check_origin still rejects
    # a foreign Origin on /live, while /socket accepts it — the frontend
    # origin never matches this endpoint's host:port.
    assert websocket_upgrade("/socket/websocket", port) =~ "101"
    assert websocket_upgrade("/live/websocket", port) =~ "403"
  end
end
