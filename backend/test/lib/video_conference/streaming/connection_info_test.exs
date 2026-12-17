defmodule VideoConference.Streaming.ConnectionInfoTest do
  use VideoConference.DataCase

  import VideoConference.StreamServiceFixtures

  alias VideoConference.AdminPortal.StreamService
  alias VideoConference.Streaming.ConnectionInfo

  defp keys do
    [
      %{key: "link123/video", country_code: "gb"},
      %{key: "link123/audio", country_code: "gb"}
    ]
  end

  describe "execute/1" do
    test "returns the resolved entries and the self app's signing parameters" do
      _self_app = self_app_fixture()
      stub_connection_info(&connection_info_response/1)

      assert {:ok, entries, signing_parameters} = ConnectionInfo.execute(keys())

      assert [
               %{
                 "key" => "link123/video",
                 "country_code" => "gb",
                 "url" => "https://link123/video.stream.example.com",
                 "cert_hash" => "hash"
               },
               %{
                 "key" => "link123/audio",
                 "country_code" => "gb",
                 "url" => "https://link123/audio.stream.example.com",
                 "cert_hash" => "hash"
               }
             ] = entries

      assert %{
               application_id: _,
               key_id: _,
               private_key: _,
               algorithm: "RS256"
             } = signing_parameters

      assert_received {:remote_request, request}
      assert request.method == "POST"

      assert request.request_path ==
               "/stream-server-admin/api/application/connection-info"

      assert request.x_api_key == ["aak_self_secret"]

      assert request.body == %{
               "keys" => [
                 %{"key" => "link123/video", "country_code" => "gb"},
                 %{"key" => "link123/audio", "country_code" => "gb"}
               ]
             }
    end

    test "returns {:error, detail} when the remote resolution answers 422" do
      _self_app = self_app_fixture()

      stub_connection_info(fn _keys ->
        {422, ~s|{"errors":{"detail":"No stream server available in \\"gb\\""}}|}
      end)

      assert {:error, ~s|No stream server available in "gb"|} = ConnectionInfo.execute(keys())
    end

    test "returns {:error, \"No stream server available\"} when the 422 body has no detail" do
      _self_app = self_app_fixture()

      stub_connection_info(fn _keys ->
        {422, ~s|{"errors":{"country_codes":["gb"]}}|}
      end)

      assert {:error, "No stream server available"} = ConnectionInfo.execute(keys())
    end

    test "returns {:error, :service_unavailable} when no self app is configured" do
      assert {:error, :service_unavailable} = ConnectionInfo.execute(keys())
    end

    test "returns {:error, :service_unavailable} when the self app has no signing key" do
      app = enabled_app_fixture()
      api_key_fixture(app)
      {:ok, _} = StreamService.mark_app_self(app)

      assert {:error, :service_unavailable} = ConnectionInfo.execute(keys())
    end

    test "returns {:error, :service_unavailable} on remote errors" do
      _self_app = self_app_fixture()

      for status <- [400, 401, 500] do
        stub_connection_info(fn _keys ->
          {status, ~s|{"errors":{"detail":"boom"}}|}
        end)

        assert {:error, :service_unavailable} = ConnectionInfo.execute(keys())
      end
    end

    test "returns {:error, :service_unavailable} on transport failures" do
      app = enabled_app_fixture(%{"host" => "http://127.0.0.1:1"})
      api_key_fixture(app)
      {:ok, _} = StreamService.mark_app_self(app)
      real_signing_key_fixture(app)

      assert {:error, :service_unavailable} = ConnectionInfo.execute(keys())
    end
  end
end
