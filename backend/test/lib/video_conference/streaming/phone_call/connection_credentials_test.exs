defmodule VideoConference.Streaming.PhoneCall.ConnectionCredentialsTest do
  use VideoConference.DataCase

  import VideoConference.StreamServiceFixtures

  alias VideoConference.AdminPortal.StreamService
  alias VideoConference.Streaming.PhoneCall

  defp credentials_opts(opts \\ []) do
    [
      phone_call_id: Keyword.get(opts, :phone_call_id, 2345),
      country_code: Keyword.get(opts, :country_code, "any"),
      participant_id: Keyword.get(opts, :participant_id, 456),
      stream_types: Keyword.get(opts, :stream_types, ["video", "audio"])
    ]
  end

  describe "connection_credentials/1" do
    test "returns per-type switchboard uris and cert hashes from the returned entries" do
      _self_app = self_app_fixture()

      stub_connection_credentials(fn body -> connection_credentials_response(body["keys"]) end)

      assert {:ok, credentials} = PhoneCall.connection_credentials(credentials_opts())

      for stream_type <- ["video", "audio"] do
        assert credentials["switchboard_#{stream_type}_uri"] ==
                 "https://#{stream_type}.stream.example.com?auth_token=tok-#{stream_type}"

        assert credentials["switchboard_#{stream_type}_server_cert_hash"] == "hash"
      end
    end

    test "emits a nil cert_hash when a returned entry carries none" do
      _self_app = self_app_fixture()

      stub_connection_credentials(fn body ->
        connection_credentials_response(body["keys"], nil)
      end)

      assert {:ok, credentials} =
               PhoneCall.connection_credentials(credentials_opts(stream_types: ["video"]))

      assert credentials["switchboard_video_server_cert_hash"] == nil
    end

    test "sends one keys entry per stream type pinned on phone_call/<type>/<phone_call_id>" do
      _self_app = self_app_fixture()

      stub_connection_credentials(fn body -> connection_credentials_response(body["keys"]) end)

      assert {:ok, _credentials} = PhoneCall.connection_credentials(credentials_opts())

      assert_received {:remote_request, request}
      assert request.method == "POST"

      assert request.request_path ==
               "/stream-server-admin/api/application/connection-credentials"

      assert request.x_api_key == ["aak_self_secret"]

      assert request.body == %{
               "participant_id" => 456,
               "keys" => [
                 %{
                   "key" => "phone_call/video/2345",
                   "country_code" => "any",
                   "stream_type" => "video"
                 },
                 %{
                   "key" => "phone_call/audio/2345",
                   "country_code" => "any",
                   "stream_type" => "audio"
                 }
               ]
             }
    end

    test "passes the given country_code and participant_id through to the request" do
      _self_app = self_app_fixture()

      stub_connection_credentials(fn body -> connection_credentials_response(body["keys"]) end)

      assert {:ok, _credentials} =
               PhoneCall.connection_credentials(
                 credentials_opts(
                   country_code: "gb",
                   participant_id: 123,
                   stream_types: ["video"]
                 )
               )

      assert_received {:remote_request, request}

      assert request.body == %{
               "participant_id" => 123,
               "keys" => [
                 %{
                   "key" => "phone_call/video/2345",
                   "country_code" => "gb",
                   "stream_type" => "video"
                 }
               ]
             }
    end

    test "returns {:error, :service_unavailable} when a returned entry is missing" do
      _self_app = self_app_fixture()

      stub_connection_credentials(fn body ->
        keys = for key <- body["keys"], key["stream_type"] == "video", do: key
        connection_credentials_response(keys)
      end)

      assert {:error, :service_unavailable} =
               PhoneCall.connection_credentials(credentials_opts())
    end

    test "returns {:error, :service_unavailable} when a returned entry carries no uri" do
      _self_app = self_app_fixture()

      stub_connection_credentials(fn body ->
        {200,
         Jason.encode!(
           for key <- body["keys"] do
             %{
               "key" => key["key"],
               "country_code" => key["country_code"],
               "stream_type" => key["stream_type"],
               "token" => "tok"
             }
           end
         )}
      end)

      assert {:error, :service_unavailable} =
               PhoneCall.connection_credentials(credentials_opts())
    end

    test "returns {:error, detail} when the remote resolution answers 422" do
      _self_app = self_app_fixture()

      stub_connection_credentials(fn _body ->
        {422, ~s|{"errors":{"detail":"No stream server available in \\"gb\\""}}|}
      end)

      assert {:error, ~s|No stream server available in "gb"|} =
               PhoneCall.connection_credentials(credentials_opts())
    end

    test "returns {:error, :service_unavailable} on remote errors" do
      _self_app = self_app_fixture()

      for status <- [400, 401, 500, 503] do
        stub_connection_credentials(fn _body ->
          {status, ~s|{"errors":{"detail":"boom"}}|}
        end)

        assert {:error, :service_unavailable} =
                 PhoneCall.connection_credentials(credentials_opts())
      end
    end

    test "returns {:error, :service_unavailable} when no self app is configured" do
      assert {:error, :service_unavailable} =
               PhoneCall.connection_credentials(credentials_opts())
    end

    test "returns {:error, :service_unavailable} when the self app has no enabled key" do
      app = enabled_app_fixture()
      api_key_fixture(app, %{"enabled" => false})
      {:ok, _} = StreamService.mark_app_self(app)

      assert {:error, :service_unavailable} =
               PhoneCall.connection_credentials(credentials_opts())
    end

    test "returns {:error, :service_unavailable} on transport failures" do
      app = enabled_app_fixture(%{"host" => "http://127.0.0.1:1"})
      api_key_fixture(app)
      {:ok, _} = StreamService.mark_app_self(app)

      assert {:error, :service_unavailable} =
               PhoneCall.connection_credentials(credentials_opts())
    end
  end
end
