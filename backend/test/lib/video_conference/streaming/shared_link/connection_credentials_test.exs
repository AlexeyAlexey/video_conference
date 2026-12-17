defmodule VideoConference.Streaming.SharedLink.ConnectionCredentialsTest do
  use VideoConference.DataCase

  import VideoConference.StreamServiceFixtures

  alias VideoConference.AdminPortal.StreamService
  alias VideoConference.Streaming.AuthTokenTestHelper
  alias VideoConference.Streaming.SharedLink

  defp credentials_opts(opts \\ []) do
    [
      link_id: Keyword.get(opts, :link_id, "link123"),
      country_code: Keyword.get(opts, :country_code, "gb"),
      stream_types: Keyword.get(opts, :stream_types, ["video", "audio"]),
      participant_id: Keyword.get(opts, :participant_id, 42)
    ]
  end

  describe "connection_credentials/1" do
    test "returns per-type switchboard uris and cert hashes from the resolved entries" do
      _self_app = self_app_fixture()
      stub_connection_info(&connection_info_response/1)

      assert {:ok, credentials} = SharedLink.connection_credentials(credentials_opts())

      for stream_type <- ["video", "audio"] do
        uri = credentials["switchboard_#{stream_type}_uri"]
        assert uri =~ "https://link123/#{stream_type}.stream.example.com/#{stream_type}"
        assert uri =~ "auth_token="
        assert credentials["switchboard_#{stream_type}_server_cert_hash"] == "hash"
      end
    end

    test "resolves one key per stream type pinned on the link_id" do
      _self_app = self_app_fixture()
      stub_connection_info(&connection_info_response/1)

      assert {:ok, _credentials} =
               SharedLink.connection_credentials(
                 credentials_opts(stream_types: ["video", "audio", "event"])
               )

      assert_received {:remote_request, request}
      assert request.method == "POST"
      assert request.request_path == "/stream-server-admin/api/application/connection-info"
      assert request.x_api_key == ["aak_self_secret"]

      assert request.body == %{
               "keys" => [
                 %{"key" => "link123/video", "country_code" => "gb"},
                 %{"key" => "link123/audio", "country_code" => "gb"},
                 %{"key" => "link123/event", "country_code" => "gb"}
               ]
             }
    end

    test "signs each stream type's auth token as a conference credential" do
      {_app, signing_key} = self_app_fixture()
      stub_connection_info(&connection_info_response/1)

      assert {:ok, credentials} =
               SharedLink.connection_credentials(credentials_opts(stream_types: ["video"]))

      assert {:ok,
              %{
                "room_id" => "conference/video/link123",
                "participant_id" => 42,
                "stream_type" => "video",
                "custom_params" => %{
                  "connection_type" => "conference",
                  "stream_type" => "video"
                }
              }} =
               AuthTokenTestHelper.parse_and_decode_token_from_uri(
                 credentials["switchboard_video_uri"],
                 %{public_key: signing_key.public_key, algorithm: signing_key.algorithm}
               )
    end

    test "returns {:error, :service_unavailable} when a resolved entry is missing" do
      _self_app = self_app_fixture()

      stub_connection_info(fn keys ->
        {200,
         Jason.encode!(
           for key <- keys, key["key"] == "link123/video" do
             %{"key" => key["key"], "country_code" => key["country_code"], "url" => "https://x"}
           end
         )}
      end)

      assert {:error, :service_unavailable} =
               SharedLink.connection_credentials(credentials_opts())
    end

    test "returns {:error, detail} when the remote resolution answers 422" do
      _self_app = self_app_fixture()

      stub_connection_info(fn _keys ->
        {422, ~s|{"errors":{"detail":"No stream server available in \\"gb\\""}}|}
      end)

      assert {:error, ~s|No stream server available in "gb"|} =
               SharedLink.connection_credentials(credentials_opts())
    end

    test "returns {:error, :service_unavailable} on remote errors" do
      _self_app = self_app_fixture()

      for status <- [400, 401, 500, 503] do
        stub_connection_info(fn _keys ->
          {status, ~s|{"errors":{"detail":"boom"}}|}
        end)

        assert {:error, :service_unavailable} =
                 SharedLink.connection_credentials(credentials_opts())
      end
    end

    test "returns {:error, :service_unavailable} when no self app is configured" do
      assert {:error, :service_unavailable} =
               SharedLink.connection_credentials(credentials_opts())
    end

    test "returns {:error, :service_unavailable} on transport failures" do
      app = enabled_app_fixture(%{"host" => "http://127.0.0.1:1"})
      api_key_fixture(app)
      {:ok, _} = StreamService.mark_app_self(app)
      real_signing_key_fixture(app)

      assert {:error, :service_unavailable} =
               SharedLink.connection_credentials(credentials_opts())
    end
  end
end
