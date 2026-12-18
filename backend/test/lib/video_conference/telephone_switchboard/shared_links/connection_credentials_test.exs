defmodule VideoConference.TelephoneSwitchboard.SharedLinks.ConnectionCredentialsTest do
  use VideoConference.DataCase

  import VideoConference.AccountsFixtures
  import VideoConference.TelephoneSwitchboard.SharedLinksFixtures
  import VideoConference.StreamServiceFixtures

  alias VideoConference.AdminPortal.StreamService
  alias VideoConference.SignalingServicesFixtures
  alias VideoConference.TelephoneSwitchboard.SharedLinks

  # Registers the self signaling service app and stubs the remote
  # shared-link-connection-credentials endpoint with a canned success
  # echoing the request's shared_link_id and country_code.
  defp stub_signaling_self_app do
    SignalingServicesFixtures.self_app_fixture()

    SignalingServicesFixtures.stub_shared_link_credentials(fn body ->
      {200,
       Jason.encode!(%{
         uri: "wss://signaling.example.com/socket",
         topic: "shared_link_conference:app-id/#{body["shared_link_id"]}",
         token: "the-join-jwt",
         country_code: body["country_code"]
       })}
    end)
  end

  describe "connection_credentials/1" do
    test "returns connection credentials for shared link without password" do
      phone = create_phone_account(unique_phone())

      attrs = %{
        "name" => "Test Link",
        "link_id" => generate_shared_link_link_id(),
        "phone_id" => phone.id,
        "password_required" => false
      }

      shared_link = create_shared_link(attrs)

      _self_app = self_app_fixture()
      stub_connection_credentials(fn body -> connection_credentials_response(body["keys"]) end)
      stub_signaling_self_app()

      assert {:ok, result} =
               SharedLinks.connection_credentials(
                 link_id: shared_link.link_id,
                 stream_types: ["video", "audio"]
               )

      assert is_map(result)
      assert result["switchboard_video_uri"]
      assert result["switchboard_audio_uri"]

      assert result["switchboard_video_server_cert_hash"]
      assert result["switchboard_audio_server_cert_hash"]
    end

    test "returns connection credentials for shared link with password" do
      phone = create_phone_account(unique_phone())

      attrs = %{
        "name" => "Test Link",
        "link_id" => generate_shared_link_link_id(),
        "phone_id" => phone.id,
        "password_required" => true,
        "password" => "secret123"
      }

      shared_link = create_shared_link(attrs)

      _self_app = self_app_fixture()
      stub_connection_credentials(fn body -> connection_credentials_response(body["keys"]) end)
      stub_signaling_self_app()

      assert {:ok, result} =
               SharedLinks.connection_credentials(
                 link_id: shared_link.link_id,
                 password: "secret123",
                 stream_types: ["video", "audio"]
               )

      assert is_map(result)
      assert result["switchboard_video_uri"]
      assert result["switchboard_audio_uri"]

      assert result["switchboard_video_server_cert_hash"]
      assert result["switchboard_audio_server_cert_hash"]
    end

    test "resolves one key per stream type pinned on the link_id" do
      phone = create_phone_account(unique_phone())

      attrs = %{
        "name" => "Test Link",
        "link_id" => generate_shared_link_link_id(),
        "phone_id" => phone.id,
        "password_required" => false
      }

      shared_link = create_shared_link(attrs)

      _self_app = self_app_fixture()
      stub_connection_credentials(fn body -> connection_credentials_response(body["keys"]) end)
      stub_signaling_self_app()

      assert {:ok, result} =
               SharedLinks.connection_credentials(
                 link_id: shared_link.link_id,
                 stream_types: ["video", "audio"]
               )

      assert_received {:remote_request, request}
      assert request.method == "POST"

      assert request.request_path =~
               "/stream-server-admin/api/application/connection-credentials"

      assert request.x_api_key == ["aak_self_secret"]

      assert request.body == %{
               "participant_id" => result["participant_id"],
               "keys" => [
                 %{
                   "key" => "conference/video/#{shared_link.link_id}",
                   "country_code" => "any",
                   "stream_type" => "video"
                 },
                 %{
                   "key" => "conference/audio/#{shared_link.link_id}",
                   "country_code" => "any",
                   "stream_type" => "audio"
                 }
               ]
             }

      assert_received {:remote_request, signaling_request}

      assert signaling_request.request_path =~
               "/signaling-server-admin/api/application/shared-link-connection-credentials"

      assert signaling_request.x_api_key == ["saak_self_secret"]
      assert signaling_request.body["country_code"] == "any"
    end

    test "resolves connection info for the link's stored country" do
      phone = create_phone_account(unique_phone())

      attrs = %{
        "name" => "Test Link",
        "link_id" => generate_shared_link_link_id(),
        "phone_id" => phone.id,
        "country" => "de",
        "password_required" => false
      }

      shared_link = create_shared_link(attrs)

      _self_app = self_app_fixture()
      stub_connection_credentials(fn body -> connection_credentials_response(body["keys"]) end)
      stub_signaling_self_app()

      assert {:ok, _result} =
               SharedLinks.connection_credentials(
                 link_id: shared_link.link_id,
                 stream_types: ["video"]
               )

      assert_received {:remote_request, request}

      assert request.body["keys"] == [
               %{
                 "key" => "conference/video/#{shared_link.link_id}",
                 "country_code" => "de",
                 "stream_type" => "video"
               }
             ]

      assert_received {:remote_request, signaling_request}
      assert signaling_request.body["country_code"] == "de"
    end

    test "maps each stream type's uri and cert_hash to its key's resolved entry" do
      phone = create_phone_account(unique_phone())

      attrs = %{
        "name" => "Test Link",
        "link_id" => generate_shared_link_link_id(),
        "phone_id" => phone.id,
        "password_required" => false
      }

      shared_link = create_shared_link(attrs)

      _self_app = self_app_fixture()

      stub_connection_credentials(fn body ->
        {200,
         Jason.encode!(
           for key <- body["keys"] do
             entry = %{
               "key" => key["key"],
               "country_code" => key["country_code"],
               "stream_type" => key["stream_type"],
               "uri" =>
                 "https://#{key["stream_type"]}.stream.example.com?auth_token=tok-#{key["stream_type"]}",
               "token" => "tok-#{key["stream_type"]}"
             }

             if key["stream_type"] == "video" do
               Map.put(entry, "cert_hash", "video-hash")
             else
               entry
             end
           end
         )}
      end)

      stub_signaling_self_app()

      assert {:ok, result} =
               SharedLinks.connection_credentials(
                 link_id: shared_link.link_id,
                 stream_types: ["video", "audio"]
               )

      assert result["switchboard_video_uri"] ==
               "https://video.stream.example.com?auth_token=tok-video"

      assert result["switchboard_audio_uri"] ==
               "https://audio.stream.example.com?auth_token=tok-audio"

      assert result["switchboard_video_server_cert_hash"] == "video-hash"
      assert result["switchboard_audio_server_cert_hash"] == nil
    end

    test "returns the remote-provided uris verbatim and sends each type's room key" do
      phone = create_phone_account(unique_phone())

      link_id = generate_shared_link_link_id()

      attrs = %{
        "name" => "Test Link",
        "link_id" => link_id,
        "phone_id" => phone.id,
        "password_required" => true,
        "password" => "secret123"
      }

      shared_link = create_shared_link(attrs)

      _self_app = self_app_fixture()
      stub_connection_credentials(fn body -> connection_credentials_response(body["keys"]) end)
      stub_signaling_self_app()

      assert {:ok,
              %{
                "switchboard_video_uri" => switchboard_video_uri,
                "switchboard_audio_uri" => switchboard_audio_uri,
                "participant_id" => participant_id
              }} =
               SharedLinks.connection_credentials(
                 link_id: shared_link.link_id,
                 password: "secret123",
                 stream_types: ["video", "audio"]
               )

      assert is_integer(participant_id)
      assert switchboard_video_uri == "https://video.stream.example.com?auth_token=tok-video"
      assert switchboard_audio_uri == "https://audio.stream.example.com?auth_token=tok-audio"

      assert_received {:remote_request, request}
      assert request.body["participant_id"] == participant_id

      assert request.body["keys"] == [
               %{
                 "key" => "conference/video/#{link_id}",
                 "country_code" => "any",
                 "stream_type" => "video"
               },
               %{
                 "key" => "conference/audio/#{link_id}",
                 "country_code" => "any",
                 "stream_type" => "audio"
               }
             ]
    end

    test "carries the signaling_server_opts resolved through the self signaling app" do
      phone = create_phone_account(unique_phone())

      link_id = generate_shared_link_link_id()

      attrs = %{
        "name" => "Test Link",
        "link_id" => link_id,
        "phone_id" => phone.id,
        "password_required" => false
      }

      shared_link = create_shared_link(attrs)

      _self_app = self_app_fixture()
      stub_connection_credentials(fn body -> connection_credentials_response(body["keys"]) end)
      stub_signaling_self_app()

      assert {:ok,
              %{
                "signaling_server_opts" => %{
                  "uri" => uri,
                  "topic" => topic,
                  "token" => token
                },
                "participant_id" => participant_id
              }} =
               SharedLinks.connection_credentials(
                 link_id: shared_link.link_id,
                 stream_types: ["video"]
               )

      assert uri == "wss://signaling.example.com/socket"
      assert topic == "shared_link_conference:app-id/#{link_id}"
      assert token == "the-join-jwt"
      assert is_integer(participant_id)

      assert_received {:remote_request, stream_request}

      assert stream_request.request_path =~
               "/stream-server-admin/api/application/connection-credentials"

      assert stream_request.body["participant_id"] == participant_id

      assert_received {:remote_request, signaling_request}

      assert signaling_request.request_path =~
               "/signaling-server-admin/api/application/shared-link-connection-credentials"

      assert signaling_request.x_api_key == ["saak_self_secret"]

      assert signaling_request.body == %{
               "country_code" => "any",
               "shared_link_id" => link_id,
               "participant_id" => participant_id
             }
    end

    test "returns {:error, :service_unavailable} when no self signaling app is configured" do
      phone = create_phone_account(unique_phone())

      attrs = %{
        "name" => "Test Link",
        "link_id" => generate_shared_link_link_id(),
        "phone_id" => phone.id,
        "password_required" => false
      }

      shared_link = create_shared_link(attrs)

      _self_app = self_app_fixture()
      stub_connection_credentials(fn body -> connection_credentials_response(body["keys"]) end)

      assert {:error, :service_unavailable} =
               SharedLinks.connection_credentials(
                 link_id: shared_link.link_id,
                 stream_types: ["video"]
               )
    end

    test "returns {:error, detail} when the signaling resolution answers 422" do
      phone = create_phone_account(unique_phone())

      attrs = %{
        "name" => "Test Link",
        "link_id" => generate_shared_link_link_id(),
        "phone_id" => phone.id,
        "password_required" => false
      }

      shared_link = create_shared_link(attrs)

      _self_app = self_app_fixture()
      stub_connection_credentials(fn body -> connection_credentials_response(body["keys"]) end)

      SignalingServicesFixtures.self_app_fixture()

      SignalingServicesFixtures.stub_shared_link_credentials(fn _body ->
        {422,
         ~s|{"errors":{"detail":"No signaling server available in \\"any\\"","country_code":"any"}}|}
      end)

      assert {:error, ~s|No signaling server available in "any"|} =
               SharedLinks.connection_credentials(
                 link_id: shared_link.link_id,
                 stream_types: ["video"]
               )
    end

    test "returns {:error, detail} when the remote resolution answers 422" do
      phone = create_phone_account(unique_phone())

      attrs = %{
        "name" => "Test Link",
        "link_id" => generate_shared_link_link_id(),
        "phone_id" => phone.id,
        "password_required" => false
      }

      shared_link = create_shared_link(attrs)

      _self_app = self_app_fixture()

      stub_connection_credentials(fn _body ->
        {422, ~s|{"errors":{"detail":"No stream server available","country_codes":["us"]}}|}
      end)

      assert {:error, "No stream server available"} =
               SharedLinks.connection_credentials(
                 link_id: shared_link.link_id,
                 stream_types: ["video"]
               )
    end

    test "returns {:error, :service_unavailable} when no self app is configured" do
      phone = create_phone_account(unique_phone())

      attrs = %{
        "name" => "Test Link",
        "link_id" => generate_shared_link_link_id(),
        "phone_id" => phone.id,
        "password_required" => false
      }

      shared_link = create_shared_link(attrs)

      assert {:error, :service_unavailable} =
               SharedLinks.connection_credentials(
                 link_id: shared_link.link_id,
                 stream_types: ["video"]
               )
    end

    test "returns {:error, :service_unavailable} when the self app has no enabled key" do
      phone = create_phone_account(unique_phone())

      attrs = %{
        "name" => "Test Link",
        "link_id" => generate_shared_link_link_id(),
        "phone_id" => phone.id,
        "password_required" => false
      }

      shared_link = create_shared_link(attrs)

      app = enabled_app_fixture()
      api_key_fixture(app, %{"enabled" => false})
      {:ok, _} = StreamService.mark_app_self(app)

      assert {:error, :service_unavailable} =
               SharedLinks.connection_credentials(
                 link_id: shared_link.link_id,
                 stream_types: ["video"]
               )
    end

    test "returns {:error, :service_unavailable} when the remote signing fails" do
      phone = create_phone_account(unique_phone())

      attrs = %{
        "name" => "Test Link",
        "link_id" => generate_shared_link_link_id(),
        "phone_id" => phone.id,
        "password_required" => false
      }

      shared_link = create_shared_link(attrs)

      _self_app = self_app_fixture()

      stub_connection_credentials(fn _body ->
        {503, ~s|{"errors":{"detail":"Service Unavailable"}}|}
      end)

      assert {:error, :service_unavailable} =
               SharedLinks.connection_credentials(
                 link_id: shared_link.link_id,
                 stream_types: ["video"]
               )
    end

    test "returns {:error, :service_unavailable} on remote errors" do
      phone = create_phone_account(unique_phone())

      attrs = %{
        "name" => "Test Link",
        "link_id" => generate_shared_link_link_id(),
        "phone_id" => phone.id,
        "password_required" => false
      }

      shared_link = create_shared_link(attrs)

      _self_app = self_app_fixture()

      for status <- [400, 401, 500] do
        stub_connection_credentials(fn _body ->
          {status, ~s|{"errors":{"detail":"boom"}}|}
        end)

        assert {:error, :service_unavailable} =
                 SharedLinks.connection_credentials(
                   link_id: shared_link.link_id,
                   stream_types: ["video"]
                 )
      end
    end

    test "returns {:error, :service_unavailable} on transport failures" do
      phone = create_phone_account(unique_phone())

      attrs = %{
        "name" => "Test Link",
        "link_id" => generate_shared_link_link_id(),
        "phone_id" => phone.id,
        "password_required" => false
      }

      shared_link = create_shared_link(attrs)

      # No plug stub — the request goes through the real adapter to an
      # unroutable port and fails at transport level.
      app = enabled_app_fixture(%{"host" => "http://127.0.0.1:1"})
      api_key_fixture(app)
      {:ok, _} = StreamService.mark_app_self(app)

      assert {:error, :service_unavailable} =
               SharedLinks.connection_credentials(
                 link_id: shared_link.link_id,
                 stream_types: ["video"]
               )
    end

    test "returns error for non-existent shared link" do
      result =
        SharedLinks.connection_credentials(link_id: "nonexistent", stream_types: ["video"])

      assert result == {:error, :not_found}
    end

    test "returns error for invalid password" do
      phone = create_phone_account(unique_phone())

      attrs = %{
        "name" => "Test Link",
        "link_id" => generate_shared_link_link_id(),
        "phone_id" => phone.id,
        "password_required" => true,
        "password" => "secret123"
      }

      shared_link = create_shared_link(attrs)

      result =
        SharedLinks.connection_credentials(
          link_id: shared_link.link_id,
          password: "wrongpassword",
          stream_types: ["video"]
        )

      assert result == {:error, "invalid password"}
    end

    test "returns error when password required but not provided" do
      phone = create_phone_account(unique_phone())

      attrs = %{
        "name" => "Test Link",
        "link_id" => generate_shared_link_link_id(),
        "phone_id" => phone.id,
        "password_required" => true,
        "password" => "secret123"
      }

      shared_link = create_shared_link(attrs)

      result =
        SharedLinks.connection_credentials(
          link_id: shared_link.link_id,
          stream_types: ["video"]
        )

      assert result == {:error, "requires password"}
    end
  end
end
