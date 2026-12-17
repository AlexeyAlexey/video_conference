defmodule VideoConference.Streaming.PhoneCall.ConnectionCredentialsTest do
  use VideoConference.DataCase

  import VideoConference.StreamServiceFixtures

  alias VideoConference.AdminPortal.StreamService
  alias VideoConference.Streaming.AuthTokenTestHelper
  alias VideoConference.Streaming.PhoneCall

  defp credentials_opts(opts \\ []) do
    [
      phone_call_id: Keyword.get(opts, :phone_call_id, 2345),
      called_at: Keyword.get(opts, :called_at, 1_700_000_000_000),
      country_code: Keyword.get(opts, :country_code, "gb"),
      from_host_id: Keyword.get(opts, :from_host_id, "local"),
      from: Keyword.get(opts, :from, 123),
      to_host_id: Keyword.get(opts, :to_host_id, "local"),
      to: Keyword.get(opts, :to, 456),
      direction: Keyword.get(opts, :direction, "outcome"),
      stream_types: Keyword.get(opts, :stream_types, ["video"])
    ]
  end

  defp decoded_token(uri, signing_key) do
    AuthTokenTestHelper.parse_and_decode_token_from_uri(uri, %{
      public_key: signing_key.public_key,
      algorithm: signing_key.algorithm
    })
  end

  describe "connection_credentials/1" do
    test "returns per-type switchboard uris and cert hashes from the resolved entries" do
      _self_app = self_app_fixture()
      stub_connection_info(&connection_info_response/1)

      assert {:ok, credentials} =
               PhoneCall.connection_credentials(
                 credentials_opts(stream_types: ["video", "audio"])
               )

      for stream_type <- ["video", "audio"] do
        uri = credentials["switchboard_#{stream_type}_uri"]
        assert uri =~ "https://2345/#{stream_type}.stream.example.com/#{stream_type}"
        assert uri =~ "auth_token="
        assert credentials["switchboard_#{stream_type}_server_cert_hash"] == "hash"
      end
    end

    test "resolves one key per stream type pinned on the phone_call_id" do
      _self_app = self_app_fixture()
      stub_connection_info(&connection_info_response/1)

      assert {:ok, _credentials} =
               PhoneCall.connection_credentials(
                 credentials_opts(stream_types: ["video", "audio"])
               )

      assert_received {:remote_request, request}
      assert request.method == "POST"
      assert request.request_path == "/stream-server-admin/api/application/connection-info"
      assert request.x_api_key == ["aak_self_secret"]

      assert request.body == %{
               "keys" => [
                 %{"key" => "2345/video", "country_code" => "gb"},
                 %{"key" => "2345/audio", "country_code" => "gb"}
               ]
             }
    end

    test "uses 'from' as participant_id for outcome direction", %{test: _test} do
      {_app, signing_key} = self_app_fixture()
      stub_connection_info(&connection_info_response/1)

      assert {:ok, %{"switchboard_video_uri" => uri}} =
               PhoneCall.connection_credentials(credentials_opts(direction: "outcome"))

      assert {:ok, %{"participant_id" => 123}} = decoded_token(uri, signing_key)
    end

    test "uses 'to' as participant_id for income direction" do
      {_app, signing_key} = self_app_fixture()
      stub_connection_info(&connection_info_response/1)

      assert {:ok, %{"switchboard_video_uri" => uri}} =
               PhoneCall.connection_credentials(credentials_opts(direction: "income"))

      assert {:ok, %{"participant_id" => 456}} = decoded_token(uri, signing_key)
    end

    test "embeds the call details in a phone_call auth token" do
      {_app, signing_key} = self_app_fixture()
      stub_connection_info(&connection_info_response/1)

      assert {:ok, %{"switchboard_video_uri" => uri}} =
               PhoneCall.connection_credentials(credentials_opts())

      assert {:ok,
              %{
                "room_id" => "phone_call/video/1700000000000/2345",
                "participant_id" => 123,
                "host" => "local",
                "custom_params" => %{
                  "connection_type" => "phone_call",
                  "stream_type" => "video",
                  "from_host_id" => "local",
                  "from" => 123,
                  "to_host_id" => "local",
                  "to" => 456,
                  "direction" => "outcome",
                  "called_at" => 1_700_000_000_000,
                  "phone_call_id" => 2345
                }
              }} = decoded_token(uri, signing_key)
    end

    test "returns {:error, :service_unavailable} when a resolved entry is missing" do
      _self_app = self_app_fixture()

      stub_connection_info(fn keys ->
        {200,
         Jason.encode!(
           for key <- keys, key["key"] == "2345/video" do
             %{"key" => key["key"], "country_code" => key["country_code"], "url" => "https://x"}
           end
         )}
      end)

      assert {:error, :service_unavailable} =
               PhoneCall.connection_credentials(
                 credentials_opts(stream_types: ["video", "audio"])
               )
    end

    test "returns {:error, detail} when the remote resolution answers 422" do
      _self_app = self_app_fixture()

      stub_connection_info(fn _keys ->
        {422, ~s|{"errors":{"detail":"No stream server available in \\"gb\\""}}|}
      end)

      assert {:error, ~s|No stream server available in "gb"|} =
               PhoneCall.connection_credentials(credentials_opts())
    end

    test "returns {:error, :service_unavailable} on remote errors" do
      _self_app = self_app_fixture()

      for status <- [400, 401, 500, 503] do
        stub_connection_info(fn _keys ->
          {status, ~s|{"errors":{"detail":"boom"}}|}
        end)

        assert {:error, :service_unavailable} =
                 PhoneCall.connection_credentials(credentials_opts())
      end
    end

    test "returns {:error, :service_unavailable} when no self app is configured" do
      assert {:error, :service_unavailable} = PhoneCall.connection_credentials(credentials_opts())
    end

    test "returns {:error, :service_unavailable} on transport failures" do
      app = enabled_app_fixture(%{"host" => "http://127.0.0.1:1"})
      api_key_fixture(app)
      {:ok, _} = StreamService.mark_app_self(app)
      real_signing_key_fixture(app)

      assert {:error, :service_unavailable} = PhoneCall.connection_credentials(credentials_opts())
    end
  end
end
