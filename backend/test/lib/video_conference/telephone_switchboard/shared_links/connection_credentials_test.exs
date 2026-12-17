defmodule VideoConference.TelephoneSwitchboard.SharedLinks.ConnectionCredentialsTest do
  use VideoConference.DataCase

  import VideoConference.AccountsFixtures
  import VideoConference.TelephoneSwitchboard.SharedLinksFixtures
  import VideoConference.StreamServiceFixtures

  alias VideoConference.AdminPortal.StreamService
  alias VideoConference.AdminPortal.StreamService.StreamServiceSigningKey
  alias VideoConference.SignalingServicesFixtures
  alias VideoConference.TelephoneSwitchboard.AuthTokenTestHelper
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
      stub_connection_info(&connection_info_response/1)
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
      stub_connection_info(&connection_info_response/1)
      stub_signaling_self_app()

      assert {:ok, result} =
               SharedLinks.connection_credentials(
                 link_id: shared_link.link_id,
                 password: "secret123",
                 stream_types: ["video", "audio", "event"]
               )

      assert is_map(result)
      assert result["switchboard_video_uri"]
      assert result["switchboard_audio_uri"]
      assert result["switchboard_event_uri"]

      assert result["switchboard_video_server_cert_hash"]
      assert result["switchboard_audio_server_cert_hash"]
      assert result["switchboard_event_server_cert_hash"]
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
      stub_connection_info(&connection_info_response/1)
      stub_signaling_self_app()

      assert {:ok, _result} =
               SharedLinks.connection_credentials(
                 link_id: shared_link.link_id,
                 stream_types: ["video", "audio", "event"]
               )

      assert_received {:remote_request, request}
      assert request.method == "POST"
      assert request.request_path =~ "/stream-server-admin/api/application/connection-info"
      assert request.x_api_key == ["aak_self_secret"]

      assert request.body == %{
               "keys" => [
                 %{
                   "key" => "#{shared_link.link_id}/video",
                   "country_code" => "any"
                 },
                 %{
                   "key" => "#{shared_link.link_id}/audio",
                   "country_code" => "any"
                 },
                 %{
                   "key" => "#{shared_link.link_id}/event",
                   "country_code" => "any"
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
      stub_connection_info(&connection_info_response/1)
      stub_signaling_self_app()

      assert {:ok, _result} =
               SharedLinks.connection_credentials(
                 link_id: shared_link.link_id,
                 stream_types: ["video"]
               )

      assert_received {:remote_request, request}

      assert request.body == %{
               "keys" => [
                 %{
                   "key" => "#{shared_link.link_id}/video",
                   "country_code" => "de"
                 }
               ]
             }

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

      stub_connection_info(fn keys ->
        {200,
         Jason.encode!(
           for key <- keys do
             entry = %{
               "key" => key["key"],
               "country_code" => key["country_code"],
               "url" => "https://#{key["key"]}.stream.example.com"
             }

             if key["key"] == "#{shared_link.link_id}/video" do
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

      assert result["switchboard_video_uri"] =~
               "https://#{shared_link.link_id}/video.stream.example.com/video"

      assert result["switchboard_audio_uri"] =~
               "https://#{shared_link.link_id}/audio.stream.example.com/audio"

      assert result["switchboard_video_server_cert_hash"] == "video-hash"
      assert result["switchboard_audio_server_cert_hash"] == nil
    end

    test "switchboard_video_uri and switchboard_audio_uri params" do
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

      {_app, signing_key} = self_app_fixture()
      stub_connection_info(&connection_info_response/1)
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

      assert {:ok,
              %{
                "room_id" => video_room_id,
                "participant_id" => ^participant_id,
                "custom_params" => %{
                  "connection_type" => "conference",
                  "stream_type" => "video"
                }
              }} =
               AuthTokenTestHelper.parse_and_decode_token_from_uri(switchboard_video_uri, %{
                 public_key: signing_key.public_key,
                 algorithm: signing_key.algorithm
               })

      assert video_room_id == "conference/video/#{link_id}"

      assert {:ok,
              %{
                "room_id" => audio_room_id,
                "participant_id" => ^participant_id,
                "custom_params" => %{
                  "connection_type" => "conference",
                  "stream_type" => "audio"
                }
              }} =
               AuthTokenTestHelper.parse_and_decode_token_from_uri(switchboard_audio_uri, %{
                 public_key: signing_key.public_key,
                 algorithm: signing_key.algorithm
               })

      assert audio_room_id == "conference/audio/#{link_id}"
    end

    test "signs each stream type's auth token with the self app's signing key" do
      phone = create_phone_account(unique_phone())

      attrs = %{
        "name" => "Test Link",
        "link_id" => generate_shared_link_link_id(),
        "phone_id" => phone.id,
        "password_required" => false
      }

      shared_link = create_shared_link(attrs)

      {app, signing_key} = self_app_fixture()
      stub_connection_info(&connection_info_response/1)
      stub_signaling_self_app()

      assert {:ok, result} =
               SharedLinks.connection_credentials(
                 link_id: shared_link.link_id,
                 stream_types: ["video", "audio"]
               )

      for stream_type <- ["video", "audio"] do
        uri = result["switchboard_#{stream_type}_uri"]
        assert {:ok, kid} = AuthTokenTestHelper.kid_from_uri(uri)
        assert kid == "#{app.id}/#{signing_key.key_id}"
      end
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
      stub_connection_info(&connection_info_response/1)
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
               "/stream-server-admin/api/application/connection-info"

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
      stub_connection_info(&connection_info_response/1)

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
      stub_connection_info(&connection_info_response/1)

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

      stub_connection_info(fn _keys ->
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

    test "returns {:error, :service_unavailable} when the self app has no signing key" do
      phone = create_phone_account(unique_phone())

      attrs = %{
        "name" => "Test Link",
        "link_id" => generate_shared_link_link_id(),
        "phone_id" => phone.id,
        "password_required" => false
      }

      shared_link = create_shared_link(attrs)

      app = enabled_app_fixture()
      api_key_fixture(app)
      {:ok, _} = StreamService.mark_app_self(app)

      assert {:error, :service_unavailable} =
               SharedLinks.connection_credentials(
                 link_id: shared_link.link_id,
                 stream_types: ["video"]
               )
    end

    test "returns {:error, :service_unavailable} when the self app's signing key is not enabled" do
      phone = create_phone_account(unique_phone())

      attrs = %{
        "name" => "Test Link",
        "link_id" => generate_shared_link_link_id(),
        "phone_id" => phone.id,
        "password_required" => false
      }

      shared_link = create_shared_link(attrs)

      app = enabled_app_fixture()
      api_key_fixture(app)
      {:ok, _} = StreamService.mark_app_self(app)
      signing_key_fixture(app, %{"enabled" => false})

      assert {:error, :service_unavailable} =
               SharedLinks.connection_credentials(
                 link_id: shared_link.link_id,
                 stream_types: ["video"]
               )
    end

    test "returns {:error, :service_unavailable} when the signing key fails to decrypt" do
      phone = create_phone_account(unique_phone())

      attrs = %{
        "name" => "Test Link",
        "link_id" => generate_shared_link_link_id(),
        "phone_id" => phone.id,
        "password_required" => false
      }

      shared_link = create_shared_link(attrs)

      app = enabled_app_fixture()
      api_key_fixture(app)
      {:ok, _} = StreamService.mark_app_self(app)
      signing_key = real_signing_key_fixture(app)

      Repo.update_all(
        from(k in StreamServiceSigningKey, where: k.id == ^signing_key.id),
        set: [private_key: "not-a-ciphertext"]
      )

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
        stub_connection_info(fn _keys ->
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
