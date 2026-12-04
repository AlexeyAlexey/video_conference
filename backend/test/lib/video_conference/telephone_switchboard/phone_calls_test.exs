defmodule VideoConference.TelephoneSwitchboard.PhoneCallsTest do
  use VideoConferenceWeb.ConnCase

  import Ecto.Query
  import VideoConference.TelephoneSwitchboard.PhoneCallFixtures
  import VideoConference.StreamServiceFixtures

  alias VideoConference.AdminPortal.StreamService
  alias VideoConference.Repo
  alias VideoConference.AdminPortal.StreamService.StreamServiceSigningKey
  alias VideoConference.TelephoneSwitchboard.AuthTokenTestHelper
  alias VideoConference.TelephoneSwitchboard.PhoneCalls
  alias VideoConference.TelephoneSwitchboard.PhoneCalls.PhoneCall

  describe "call_to/1" do
    test "creates a phone call successfully" do
      attrs = %{
        from: 123,
        to: 456,
        called_at: DateTime.utc_now()
      }

      assert {:ok, %PhoneCall{} = phone_call} = PhoneCalls.call_to(attrs)
      assert is_integer(phone_call.called_at)

      participants =
        phone_call
        |> PhoneCalls.list_participants()
        |> Enum.map(&Map.take(&1, [:direction, :phone, :phone_call_id, :phone_call_called_at]))
        |> Enum.sort_by(& &1.direction)

      assert [
               %{
                 direction: "income",
                 phone: 456,
                 phone_call_id: income_call_id,
                 phone_call_called_at: income_called_at
               },
               %{
                 direction: "outcome",
                 phone: 123,
                 phone_call_id: outcome_call_id,
                 phone_call_called_at: outcome_called_at
               }
             ] = participants

      assert income_call_id == phone_call.id
      assert outcome_call_id == phone_call.id
      assert DateTime.to_unix(income_called_at, :millisecond) == phone_call.called_at
      assert DateTime.to_unix(outcome_called_at, :millisecond) == phone_call.called_at
    end

    test "creates a phone call with all fields" do
      attrs = %{
        from_host_id: 1,
        from: 123,
        to_host_id: 2,
        to: 456,
        called_at: DateTime.utc_now()
      }

      assert {:ok, %PhoneCall{} = phone_call} = PhoneCalls.call_to(attrs)

      participants = PhoneCalls.list_participants(phone_call)
      outcome = Enum.find(participants, &(&1.direction == "outcome"))
      income = Enum.find(participants, &(&1.direction == "income"))

      assert %{host_id: 1, phone: 123} = Map.take(outcome, [:host_id, :phone])
      assert %{host_id: 2, phone: 456} = Map.take(income, [:host_id, :phone])
    end

    test "leaves the country unset when none is provided" do
      attrs = %{
        from: 123,
        to: 456,
        called_at: DateTime.utc_now()
      }

      assert {:ok, %PhoneCall{country: nil}} = PhoneCalls.call_to(attrs)
    end

    test "persists an explicit country" do
      attrs = %{
        from: 123,
        to: 456,
        country: "de",
        called_at: DateTime.utc_now()
      }

      assert {:ok, %PhoneCall{country: "de"}} = PhoneCalls.call_to(attrs)
    end

    test "rejects an unsupported country" do
      for country <- ["any", "xx"] do
        attrs = %{
          from: 123,
          to: 456,
          country: country,
          called_at: DateTime.utc_now()
        }

        assert {:error, %Ecto.Changeset{} = changeset} = PhoneCalls.call_to(attrs)
        assert %{country: ["is invalid"]} = VideoConference.DataCase.errors_on(changeset)
      end
    end
  end

  describe "current_income_calls/1" do
    test "returns calls within the last 30 seconds" do
      to = 123

      create_phone_call(%{
        from: 432,
        to: to,
        called_at: DateTime.utc_now()
      })

      create_phone_call(%{
        from: 4567,
        to: to,
        called_at: ~U[2026-06-01 08:08:25.747857Z]
      })

      assert PhoneCalls.current_income_calls(to: to) == [
               %{from: 432, from_host_id: nil}
             ]
    end
  end

  describe "connection_credentials/1" do
    setup do
      {app, signing_key} = self_app_fixture()
      stub_connection_info(&connection_info_response/1)
      {:ok, app: app, signing_key: signing_key}
    end

    test "returns connection options for audio and video streams" do
      result =
        PhoneCalls.connection_credentials(
          from_host_id: "local",
          from: 123,
          to_host_id: "local",
          to: 456,
          direction: "outcome",
          stream_types: ["audio", "video", "event"]
        )

      assert {:ok, connection_options} = result
      assert is_map(connection_options)

      assert %{
               "switchboard_audio_server_cert_hash" => switchboard_audio_server_cert_hash,
               "switchboard_audio_uri" => switchboard_audio_uri,
               "switchboard_video_server_cert_hash" => switchboard_video_server_cert_hash,
               "switchboard_video_uri" => switchboard_video_uri,
               "switchboard_event_uri" => switchboard_event_uri
             } = connection_options

      assert switchboard_audio_server_cert_hash
      assert switchboard_audio_uri
      assert switchboard_video_server_cert_hash
      assert switchboard_video_uri
      assert switchboard_event_uri
    end

    test "resolves one key per stream type pinned on the phone_call_id" do
      assert {:ok, _connection_options} =
               PhoneCalls.connection_credentials(
                 from_host_id: "local",
                 from: 123,
                 to_host_id: "local",
                 to: 456,
                 direction: "outcome",
                 stream_types: ["audio", "video"]
               )

      assert_received {:remote_request, request}
      assert request.method == "POST"
      assert request.request_path =~ "/stream-server-admin/api/application/connection-info"
      assert request.x_api_key == ["aak_self_secret"]

      assert [
               %{"key" => audio_key, "country_code" => "any"},
               %{"key" => video_key, "country_code" => "any"}
             ] = request.body["keys"]

      assert audio_key =~ ~r/^\d+\/audio$/
      assert video_key =~ ~r/^\d+\/video$/

      assert String.trim_trailing(audio_key, "/audio") ==
               String.trim_trailing(video_key, "/video")
    end

    test "switchboard_video_uri and switchboard_audio_uri params", %{signing_key: signing_key} do
      from = 123
      to = 456

      result =
        PhoneCalls.connection_credentials(
          from_host_id: "local",
          from: from,
          to_host_id: "local",
          to: to,
          direction: "outcome",
          stream_types: ["audio", "video"]
        )

      assert {:ok, connection_options} = result
      assert is_map(connection_options)

      assert %{
               "switchboard_audio_server_cert_hash" => _,
               "switchboard_audio_uri" => switchboard_audio_uri,
               "switchboard_video_server_cert_hash" => _,
               "switchboard_video_uri" => switchboard_video_uri
             } = connection_options

      verification_key = %{
        public_key: signing_key.public_key,
        algorithm: signing_key.algorithm
      }

      assert {:ok,
              %{
                "room_id" => audio_room_id,
                "participant_id" => ^from,
                "host" => "local",
                "custom_params" => %{
                  "from" => ^from,
                  "from_host_id" => "local",
                  "to" => ^to,
                  "to_host_id" => "local",
                  "direction" => "outcome",
                  "connection_type" => "phone_call",
                  "stream_type" => "audio",
                  "called_at" => audio_called_at,
                  "phone_call_id" => audio_phone_call_id
                }
              }} =
               AuthTokenTestHelper.parse_and_decode_token_from_uri(
                 switchboard_audio_uri,
                 verification_key
               )

      assert audio_room_id == "phone_call/audio/#{audio_called_at}/#{audio_phone_call_id}"

      assert {:ok,
              %{
                "room_id" => video_room_id,
                "participant_id" => ^from,
                "host" => "local",
                "custom_params" => %{
                  "from" => ^from,
                  "from_host_id" => "local",
                  "to" => ^to,
                  "to_host_id" => "local",
                  "direction" => "outcome",
                  "connection_type" => "phone_call",
                  "stream_type" => "video",
                  "called_at" => video_called_at,
                  "phone_call_id" => video_phone_call_id
                }
              }} =
               AuthTokenTestHelper.parse_and_decode_token_from_uri(
                 switchboard_video_uri,
                 verification_key
               )

      assert video_room_id == "phone_call/video/#{video_called_at}/#{video_phone_call_id}"

      assert audio_phone_call_id == video_phone_call_id
      assert audio_called_at == video_called_at
      assert audio_room_id != video_room_id
    end

    test "signs each stream type's auth token with the self app's signing key", %{
      app: app,
      signing_key: signing_key
    } do
      assert {:ok, result} =
               PhoneCalls.connection_credentials(
                 from_host_id: "local",
                 from: 123,
                 to_host_id: "local",
                 to: 456,
                 direction: "outcome",
                 stream_types: ["video", "audio"]
               )

      for stream_type <- ["video", "audio"] do
        uri = result["switchboard_#{stream_type}_uri"]
        assert {:ok, kid} = AuthTokenTestHelper.kid_from_uri(uri)
        assert kid == "#{app.id}/#{signing_key.key_id}"
      end
    end

    test "income direction returns credentials for the pending call", %{
      signing_key: signing_key
    } do
      from = 123
      to = 456

      verification_key = %{
        public_key: signing_key.public_key,
        algorithm: signing_key.algorithm
      }

      {:ok, outcome_options} =
        PhoneCalls.connection_credentials(
          from_host_id: "local",
          from: from,
          to_host_id: "local",
          to: to,
          direction: "outcome",
          stream_types: ["video"]
        )

      {:ok, income_options} =
        PhoneCalls.connection_credentials(
          from_host_id: "local",
          from: from,
          to_host_id: "local",
          to: to,
          direction: "income",
          stream_types: ["video"]
        )

      assert {:ok, %{"room_id" => outcome_room_id, "participant_id" => ^from}} =
               AuthTokenTestHelper.parse_and_decode_token_from_uri(
                 outcome_options["switchboard_video_uri"],
                 verification_key
               )

      assert {:ok, %{"room_id" => income_room_id, "participant_id" => ^to}} =
               AuthTokenTestHelper.parse_and_decode_token_from_uri(
                 income_options["switchboard_video_uri"],
                 verification_key
               )

      assert outcome_room_id == income_room_id
    end

    test "outcome and income uris resolve to the same server per stream type", %{
      signing_key: signing_key
    } do
      from = 123
      to = 456

      {:ok, outcome_options} =
        PhoneCalls.connection_credentials(
          from_host_id: "local",
          from: from,
          to_host_id: "local",
          to: to,
          direction: "outcome",
          stream_types: ["audio", "video"]
        )

      {:ok, income_options} =
        PhoneCalls.connection_credentials(
          from_host_id: "local",
          from: from,
          to_host_id: "local",
          to: to,
          direction: "income",
          stream_types: ["audio", "video"]
        )

      verification_key = %{
        public_key: signing_key.public_key,
        algorithm: signing_key.algorithm
      }

      for stream_type <- ["audio", "video"] do
        uri_key = "switchboard_#{stream_type}_uri"

        assert uri_without_token(outcome_options[uri_key]) ==
                 uri_without_token(income_options[uri_key])

        assert {:ok, %{"room_id" => room_id}} =
                 AuthTokenTestHelper.parse_and_decode_token_from_uri(
                   income_options[uri_key],
                   verification_key
                 )

        assert room_id =~ "phone_call/#{stream_type}/"
      end
    end

    test "income direction returns error when there is no pending call" do
      result =
        PhoneCalls.connection_credentials(
          from_host_id: "local",
          from: 123,
          to_host_id: "local",
          to: 456,
          direction: "income",
          stream_types: ["audio"]
        )

      assert {:error, "call_not_found"} = result
    end

    test "returns error when calling yourself" do
      result =
        PhoneCalls.connection_credentials(
          from_host_id: "local",
          from: 123,
          to_host_id: "local",
          to: 123,
          direction: "outcome",
          stream_types: ["audio"]
        )

      assert {:error, "You are trying to call yourself"} = result
    end

    test "returns connection options for audio only" do
      result =
        PhoneCalls.connection_credentials(
          from_host_id: "local",
          from: 123,
          to_host_id: "local",
          to: 456,
          direction: "outcome",
          stream_types: ["audio"]
        )

      assert {:ok, connection_options} = result
      assert is_map(connection_options)

      assert %{
               "switchboard_audio_server_cert_hash" => switchboard_audio_server_cert_hash,
               "switchboard_audio_uri" => switchboard_audio_uri
             } = connection_options

      assert switchboard_audio_server_cert_hash
      assert switchboard_audio_uri
    end

    test "returns connection options for video only" do
      result =
        PhoneCalls.connection_credentials(
          from_host_id: "local",
          from: 123,
          to_host_id: "local",
          to: 456,
          direction: "outcome",
          stream_types: ["video"]
        )

      assert {:ok, connection_options} = result
      assert is_map(connection_options)

      assert %{
               "switchboard_video_server_cert_hash" => switchboard_video_server_cert_hash,
               "switchboard_video_uri" => switchboard_video_uri
             } = connection_options

      assert switchboard_video_server_cert_hash
      assert switchboard_video_uri
    end
  end

  describe "connection_credentials/1 failures" do
    test "returns {:error, :service_unavailable} when no self app is configured" do
      assert {:error, :service_unavailable} =
               PhoneCalls.connection_credentials(
                 from_host_id: "local",
                 from: 123,
                 to_host_id: "local",
                 to: 456,
                 direction: "outcome",
                 stream_types: ["video"]
               )
    end

    test "returns {:error, :service_unavailable} when the self app has no enabled key" do
      app = enabled_app_fixture()
      api_key_fixture(app, %{"enabled" => false})
      {:ok, _} = StreamService.mark_app_self(app)

      assert {:error, :service_unavailable} =
               PhoneCalls.connection_credentials(
                 from_host_id: "local",
                 from: 123,
                 to_host_id: "local",
                 to: 456,
                 direction: "outcome",
                 stream_types: ["video"]
               )
    end

    test "returns {:error, :service_unavailable} when the self app has no signing key" do
      app = enabled_app_fixture()
      api_key_fixture(app)
      {:ok, _} = StreamService.mark_app_self(app)

      assert {:error, :service_unavailable} =
               PhoneCalls.connection_credentials(
                 from_host_id: "local",
                 from: 123,
                 to_host_id: "local",
                 to: 456,
                 direction: "outcome",
                 stream_types: ["video"]
               )
    end

    test "returns {:error, :service_unavailable} when the signing key fails to decrypt" do
      app = enabled_app_fixture()
      api_key_fixture(app)
      {:ok, _} = StreamService.mark_app_self(app)
      signing_key = real_signing_key_fixture(app)

      Repo.update_all(
        from(k in StreamServiceSigningKey, where: k.id == ^signing_key.id),
        set: [private_key: "not-a-ciphertext"]
      )

      assert {:error, :service_unavailable} =
               PhoneCalls.connection_credentials(
                 from_host_id: "local",
                 from: 123,
                 to_host_id: "local",
                 to: 456,
                 direction: "outcome",
                 stream_types: ["video"]
               )
    end

    test "returns {:error, :service_unavailable} on remote errors" do
      _self_app = self_app_fixture()

      for status <- [400, 401, 500] do
        stub_connection_info(fn _keys ->
          {status, ~s|{"errors":{"detail":"boom"}}|}
        end)

        assert {:error, :service_unavailable} =
                 PhoneCalls.connection_credentials(
                   from_host_id: "local",
                   from: 123,
                   to_host_id: "local",
                   to: 456,
                   direction: "outcome",
                   stream_types: ["video"]
                 )
      end
    end

    test "returns {:error, :service_unavailable} on transport failures" do
      # No plug stub — the request goes through the real adapter to an
      # unroutable port and fails at transport level.
      app = enabled_app_fixture(%{"host" => "http://127.0.0.1:1"})
      api_key_fixture(app)
      {:ok, _} = StreamService.mark_app_self(app)
      real_signing_key_fixture(app)

      assert {:error, :service_unavailable} =
               PhoneCalls.connection_credentials(
                 from_host_id: "local",
                 from: 123,
                 to_host_id: "local",
                 to: 456,
                 direction: "outcome",
                 stream_types: ["video"]
               )
    end

    test "returns {:error, detail} when the remote resolution answers 422" do
      _self_app = self_app_fixture()

      stub_connection_info(fn _keys ->
        {422, ~s|{"errors":{"detail":"No stream server available","country_codes":["us"]}}|}
      end)

      assert {:error, "No stream server available"} =
               PhoneCalls.connection_credentials(
                 from_host_id: "local",
                 from: 123,
                 to_host_id: "local",
                 to: 456,
                 direction: "outcome",
                 stream_types: ["video"]
               )
    end
  end

  defp uri_without_token(uri) do
    uri |> String.split("?") |> hd()
  end
end
