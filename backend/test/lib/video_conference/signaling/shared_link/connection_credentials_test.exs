defmodule VideoConference.Signaling.SharedLink.ConnectionCredentialsTest do
  use VideoConference.DataCase

  alias VideoConference.AdminPortal.StreamService
  alias VideoConference.Signaling.AuthTokenTestHelper
  alias VideoConference.Signaling.SharedLink

  describe "connection_credentials/1" do
    test "returns signaling_server_opts with the socket uri, topic, and join token" do
      assert {:ok,
              %{
                "signaling_server_opts" => %{
                  "uri" => uri,
                  "topic" => topic,
                  "token" => token
                }
              }} =
               SharedLink.connection_credentials(link_id: "link123", participant_id: 42)

      parsed = URI.parse(uri)
      assert parsed.scheme == "ws"
      assert parsed.host == "127.0.0.1"
      assert parsed.port == 4100
      assert parsed.path == "/socket/websocket"

      assert topic == "shared_link_conference:link123"

      assert {:ok, claims} = AuthTokenTestHelper.verify_token(token)
      assert claims["topic_prefix"] == "shared_link_conference:"
      assert claims["shared_link_id"] == "link123"
      assert claims["participant_id"] == 42
      assert is_number(claims["exp"]) and claims["exp"] > Joken.current_time()
    end

    test "returns {:error, :service_unavailable} when the url is not configured" do
      {_public_pem, private_pem} = StreamService.generate_key_pair("RS256")

      AuthTokenTestHelper.stub_signaling_config(private_key: private_pem)

      assert {:error, :service_unavailable} =
               SharedLink.connection_credentials(link_id: "link123", participant_id: 42)
    end

    test "returns {:error, :service_unavailable} when the private key is not configured" do
      AuthTokenTestHelper.stub_signaling_config(url: "ws://127.0.0.1:4100/socket")

      assert {:error, :service_unavailable} =
               SharedLink.connection_credentials(link_id: "link123", participant_id: 42)
    end

    test "returns {:error, :service_unavailable} when the private key is not a usable key" do
      AuthTokenTestHelper.stub_signaling_config(
        url: "ws://127.0.0.1:4100/socket",
        private_key: "not-a-pem"
      )

      assert {:error, :service_unavailable} =
               SharedLink.connection_credentials(link_id: "link123", participant_id: 42)
    end
  end
end
