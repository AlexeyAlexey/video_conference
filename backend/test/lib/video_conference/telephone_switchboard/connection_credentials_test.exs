defmodule VideoConference.TelephoneSwitchboard.ConnectionCredentialsTest do
  use VideoConferenceWeb.ConnCase

  alias VideoConference.AdminPortal.StreamService
  alias VideoConference.TelephoneSwitchboard.AuthTokenTestHelper
  alias VideoConference.TelephoneSwitchboard.ConnectionCredentials

  describe "for/1 with conference connection" do
    test "returns video credentials built from the resolved url and cert_hash" do
      assert {:ok, credentials} =
               ConnectionCredentials.for(
                 connection_type: "conference",
                 stream_type: "video",
                 conference_id: 123,
                 participant_id: 42,
                 uri: "https://resolved.example.com:4433",
                 cert_hash: "abc123",
                 signing_parameters: signing_parameters()
               )

      assert %{
               "switchboard_video_uri" => uri,
               "switchboard_video_server_cert_hash" => cert_hash
             } = credentials

      assert cert_hash == "abc123"
      assert_resolved_stream_uri(uri, "video", "https://resolved.example.com:4433")
    end

    test "returns audio credentials built from the resolved url" do
      assert {:ok, credentials} =
               ConnectionCredentials.for(
                 connection_type: "conference",
                 stream_type: "audio",
                 conference_id: 123,
                 participant_id: 42,
                 uri: "https://resolved.example.com:4433",
                 cert_hash: "abc123",
                 signing_parameters: signing_parameters()
               )

      assert %{
               "switchboard_audio_uri" => uri,
               "switchboard_audio_server_cert_hash" => "abc123"
             } = credentials

      assert_resolved_stream_uri(uri, "audio", "https://resolved.example.com:4433")
    end

    test "returns event credentials built from the resolved url" do
      assert {:ok, credentials} =
               ConnectionCredentials.for(
                 connection_type: "conference",
                 stream_type: "event",
                 conference_id: 123,
                 participant_id: 42,
                 uri: "https://resolved.example.com:4433",
                 cert_hash: "abc123",
                 signing_parameters: signing_parameters()
               )

      assert %{
               "switchboard_event_uri" => uri,
               "switchboard_event_server_cert_hash" => "abc123"
             } = credentials

      assert_resolved_stream_uri(uri, "event", "https://resolved.example.com:4433")
    end

    test "emits a nil cert_hash when the resolved entry has none" do
      assert {:ok, credentials} =
               ConnectionCredentials.for(
                 connection_type: "conference",
                 stream_type: "video",
                 conference_id: 123,
                 participant_id: 42,
                 uri: "https://resolved.example.com:4433",
                 cert_hash: nil,
                 signing_parameters: signing_parameters()
               )

      assert %{
               "switchboard_video_uri" => uri,
               "switchboard_video_server_cert_hash" => nil
             } = credentials

      assert_resolved_stream_uri(uri, "video", "https://resolved.example.com:4433")
    end

    test "embeds connection params in the auth token" do
      conference_id = 123
      participant_id = 42
      signing_key = signing_key_pair("RS256")

      assert {:ok, %{"switchboard_video_uri" => uri}} =
               ConnectionCredentials.for(
                 connection_type: "conference",
                 stream_type: "video",
                 conference_id: conference_id,
                 participant_id: participant_id,
                 uri: "https://resolved.example.com:4433",
                 cert_hash: nil,
                 signing_parameters: signing_key.parameters
               )

      assert {:ok,
              %{
                "room_id" => room_id,
                "participant_id" => ^participant_id,
                "stream_type" => "video",
                "custom_params" => %{
                  "connection_type" => "conference",
                  "stream_type" => "video"
                }
              }} =
               AuthTokenTestHelper.parse_and_decode_token_from_uri(uri, %{
                 public_key: signing_key.public_key,
                 algorithm: "RS256"
               })

      assert room_id == "conference/video/#{conference_id}"

      assert {:ok, kid} = AuthTokenTestHelper.kid_from_uri(uri)

      assert kid ==
               "#{signing_key.parameters.application_id}/#{signing_key.parameters.key_id}"
    end

    test "signs the auth token with the signing parameters' algorithm" do
      signing_key = signing_key_pair("ES256")

      assert {:ok, %{"switchboard_video_uri" => uri}} =
               ConnectionCredentials.for(
                 connection_type: "conference",
                 stream_type: "video",
                 conference_id: 123,
                 participant_id: 42,
                 uri: "https://resolved.example.com:4433",
                 cert_hash: nil,
                 signing_parameters: signing_key.parameters
               )

      assert {:ok, %{"room_id" => "conference/video/123"}} =
               AuthTokenTestHelper.parse_and_decode_token_from_uri(uri, %{
                 public_key: signing_key.public_key,
                 algorithm: "ES256"
               })

      assert {:ok, kid} = AuthTokenTestHelper.kid_from_uri(uri)

      assert kid ==
               "#{signing_key.parameters.application_id}/#{signing_key.parameters.key_id}"
    end

    test "returns error for invalid stream_type" do
      assert {:error, "stream_type_format_is_wrong"} =
               ConnectionCredentials.for(
                 connection_type: "conference",
                 stream_type: "smoke_signals",
                 conference_id: 12345,
                 participant_id: 123,
                 uri: "https://resolved.example.com:4433",
                 cert_hash: nil,
                 signing_parameters: signing_parameters()
               )
    end

    test "raises when participant_id is not an integer" do
      assert_raise FunctionClauseError, fn ->
        ConnectionCredentials.for(
          connection_type: "conference",
          stream_type: "video",
          conference_id: "conf-123",
          participant_id: nil,
          uri: "https://resolved.example.com:4433",
          cert_hash: nil,
          signing_parameters: signing_parameters()
        )
      end
    end
  end

  describe "for/1 with phone_call connection" do
    test "returns credentials for each stream type built from the resolved url" do
      for stream_type <- ["video", "audio", "event"] do
        assert {:ok, credentials} =
                 ConnectionCredentials.for(
                   connection_type: "phone_call",
                   stream_type: stream_type,
                   from_host_id: "local",
                   from: 123,
                   to_host_id: "local",
                   to: 456,
                   phone_call_id: 2345,
                   called_at: 111_111_111,
                   direction: "outcome",
                   host: "local",
                   uri: "https://resolved.example.com:4433",
                   cert_hash: nil,
                   signing_parameters: signing_parameters()
                 )

        uri_key = "switchboard_#{stream_type}_uri"
        cert_hash_key = "switchboard_#{stream_type}_server_cert_hash"

        assert %{^uri_key => uri, ^cert_hash_key => cert_hash} = credentials
        assert cert_hash == nil
        assert_resolved_stream_uri(uri, stream_type, "https://resolved.example.com:4433")
      end
    end

    test "uses 'from' as participant_id for outcome direction" do
      from = 123
      signing_key = signing_key_pair("RS256")

      assert {:ok, %{"switchboard_video_uri" => uri}} =
               ConnectionCredentials.for(
                 connection_type: "phone_call",
                 stream_type: "video",
                 from_host_id: "local",
                 from: from,
                 to_host_id: "local",
                 to: 456,
                 phone_call_id: 2345,
                 called_at: 111_111_111,
                 direction: "outcome",
                 host: "local",
                 uri: "https://resolved.example.com:4433",
                 cert_hash: nil,
                 signing_parameters: signing_key.parameters
               )

      assert {:ok, %{"participant_id" => ^from}} =
               AuthTokenTestHelper.parse_and_decode_token_from_uri(uri, %{
                 public_key: signing_key.public_key,
                 algorithm: "RS256"
               })
    end

    test "uses 'to' as participant_id for income direction" do
      to = 456
      signing_key = signing_key_pair("RS256")

      assert {:ok, %{"switchboard_video_uri" => uri}} =
               ConnectionCredentials.for(
                 connection_type: "phone_call",
                 stream_type: "video",
                 from_host_id: "local",
                 from: 123,
                 to_host_id: "local",
                 to: to,
                 phone_call_id: 2345,
                 called_at: 111_111_111,
                 direction: "income",
                 host: "local",
                 uri: "https://resolved.example.com:4433",
                 cert_hash: nil,
                 signing_parameters: signing_key.parameters
               )

      assert {:ok, %{"participant_id" => ^to}} =
               AuthTokenTestHelper.parse_and_decode_token_from_uri(uri, %{
                 public_key: signing_key.public_key,
                 algorithm: "RS256"
               })
    end

    test "embeds call details in the auth token signed with the signing key" do
      called_at = 1_700_000_000_000
      phone_call_id = "call-789"
      signing_key = signing_key_pair("RS256")

      assert {:ok, %{"switchboard_audio_uri" => uri}} =
               ConnectionCredentials.for(
                 connection_type: "phone_call",
                 stream_type: "audio",
                 from_host_id: "local",
                 from: 123,
                 to_host_id: "local",
                 to: 456,
                 phone_call_id: phone_call_id,
                 called_at: called_at,
                 direction: "income",
                 host: "local",
                 uri: "https://resolved.example.com:4433",
                 cert_hash: nil,
                 signing_parameters: signing_key.parameters
               )

      assert {:ok,
              %{
                "room_id" => room_id,
                "participant_id" => 456,
                "host" => "local",
                "stream_type" => "audio",
                "custom_params" => %{
                  "connection_type" => "phone_call",
                  "stream_type" => "audio",
                  "from_host_id" => "local",
                  "from" => 123,
                  "to_host_id" => "local",
                  "to" => 456,
                  "direction" => "income",
                  "called_at" => ^called_at,
                  "phone_call_id" => ^phone_call_id
                }
              }} =
               AuthTokenTestHelper.parse_and_decode_token_from_uri(uri, %{
                 public_key: signing_key.public_key,
                 algorithm: "RS256"
               })

      assert room_id == "phone_call/audio/#{called_at}/#{phone_call_id}"

      assert {:ok, kid} = AuthTokenTestHelper.kid_from_uri(uri)

      assert kid ==
               "#{signing_key.parameters.application_id}/#{signing_key.parameters.key_id}"
    end
  end

  defp signing_parameters(algorithm \\ "RS256"), do: signing_key_pair(algorithm).parameters

  defp signing_key_pair(algorithm) do
    {public_pem, private_pem} = StreamService.generate_key_pair(algorithm)

    %{
      parameters: %{
        application_id: Ecto.UUID.generate(),
        key_id: Ecto.UUID.generate(),
        private_key: private_pem,
        algorithm: algorithm
      },
      public_key: public_pem
    }
  end

  defp assert_resolved_stream_uri(uri, stream_type, resolved_url) do
    base = URI.parse(resolved_url)
    parsed = URI.parse(uri)

    assert parsed.scheme == base.scheme
    assert parsed.host == base.host
    assert parsed.port == base.port
    assert parsed.path == "/#{stream_type}"
    assert parsed.query =~ "auth_token="
  end
end
