defmodule VideoConference.Signaling.SharedLink.ConnectionCredentialsTest do
  use VideoConference.DataCase

  import VideoConference.SignalingServicesFixtures

  alias VideoConference.AdminPortal.SignalingServices
  alias VideoConference.Signaling.SharedLink

  defp credentials_response(country_code \\ "gb") do
    {200,
     Jason.encode!(%{
       uri: "wss://signaling.example.com/socket",
       topic: "shared_link_conference:app-id/link123",
       token: "the-join-jwt",
       country_code: country_code
     })}
  end

  describe "connection_credentials/1" do
    test "returns signaling_server_opts resolved through the self app credential" do
      _self_app = self_app_fixture()
      stub_shared_link_credentials(fn _body -> credentials_response() end)

      assert {:ok,
              %{
                "signaling_server_opts" => %{
                  "uri" => "wss://signaling.example.com/socket",
                  "topic" => "shared_link_conference:app-id/link123",
                  "token" => "the-join-jwt"
                }
              }} =
               SharedLink.connection_credentials(
                 link_id: "link123",
                 participant_id: 42,
                 country_code: "gb"
               )

      assert_received {:remote_request, request}
      assert request.method == "POST"

      assert request.request_path ==
               "/signaling-server-admin/api/application/shared-link-connection-credentials"

      assert request.x_api_key == ["saak_self_secret"]

      assert request.body == %{
               "country_code" => "gb",
               "shared_link_id" => "link123",
               "participant_id" => 42
             }
    end

    test "returns {:error, detail} when the remote resolution answers 422" do
      _self_app = self_app_fixture()

      stub_shared_link_credentials(fn _body ->
        {422,
         ~s|{"errors":{"detail":"No signaling server available in \\"us\\"","country_code":"us"}}|}
      end)

      assert {:error, ~s|No signaling server available in "us"|} =
               SharedLink.connection_credentials(
                 link_id: "link123",
                 participant_id: 42,
                 country_code: "us"
               )
    end

    test "returns {:error, :service_unavailable} when no self app is configured" do
      assert {:error, :service_unavailable} =
               SharedLink.connection_credentials(
                 link_id: "link123",
                 participant_id: 42,
                 country_code: "any"
               )
    end

    test "returns {:error, :service_unavailable} when the self app has no enabled key" do
      app = enabled_app_fixture()
      api_key_fixture(app, %{"enabled" => false})
      {:ok, _} = SignalingServices.mark_app_self(app)

      assert {:error, :service_unavailable} =
               SharedLink.connection_credentials(
                 link_id: "link123",
                 participant_id: 42,
                 country_code: "any"
               )
    end

    test "returns {:error, :service_unavailable} on remote failures" do
      _self_app = self_app_fixture()

      for status <- [400, 401, 500] do
        stub_shared_link_credentials(fn _body ->
          {status, ~s|{"errors":{"detail":"boom"}}|}
        end)

        assert {:error, :service_unavailable} =
                 SharedLink.connection_credentials(
                   link_id: "link123",
                   participant_id: 42,
                   country_code: "any"
                 )
      end
    end

    test "returns {:error, :service_unavailable} on a malformed success response" do
      _self_app = self_app_fixture()

      stub_shared_link_credentials(fn _body ->
        {200, ~s|{"country_code":"gb"}|}
      end)

      assert {:error, :service_unavailable} =
               SharedLink.connection_credentials(
                 link_id: "link123",
                 participant_id: 42,
                 country_code: "gb"
               )
    end

    test "returns {:error, :service_unavailable} on transport failures" do
      app = enabled_app_fixture(%{"host" => "http://127.0.0.1:1"})
      api_key_fixture(app)
      {:ok, _} = SignalingServices.mark_app_self(app)

      assert {:error, :service_unavailable} =
               SharedLink.connection_credentials(
                 link_id: "link123",
                 participant_id: 42,
                 country_code: "any"
               )
    end
  end
end
