defmodule VideoConferenceWeb.SharedLinkPublicControllerTest do
  use VideoConferenceWeb.ConnCase

  import VideoConference.AccountsFixtures
  import VideoConference.CustomCase
  import VideoConference.TelephoneSwitchboard.SharedLinksFixtures

  import VideoConference.StreamServiceFixtures,
    except: [
      self_app_fixture: 0,
      stub_remote: 1,
      stub_connection_info: 1,
      connection_info_response: 1,
      connection_info_response: 2
    ]

  alias VideoConference.AdminPortal.StreamService
  alias VideoConference.SignalingServicesFixtures
  alias VideoConference.TelephoneSwitchboard.AuthTokenTestHelper

  setup %{conn: conn} do
    phone =
      create_phone_account(unique_phone(), generate_password())

    conn =
      conn
      |> put_req_header("accept", "application/json")

    {:ok, conn: conn, phone: phone}
  end

  defp stub_remote(plug) do
    Application.put_env(:video_conference, :stream_service_rest_api, plug: plug)

    on_exit(fn ->
      Application.delete_env(:video_conference, :stream_service_rest_api)
    end)
  end

  # Registers a self stream service app with an enabled API key — the
  # credential conference credential resolution calls the remote with —
  # and an enabled published signing key backed by a real key pair, the
  # signer of issued auth tokens. Returns `{app, signing_key}`.
  defp self_app_fixture do
    app = enabled_app_fixture(%{"host" => "https://self.example.com"})
    api_key_fixture(app, %{"api_key" => "aak_self_secret"})
    {:ok, _} = StreamService.mark_app_self(app)

    {public_pem, private_pem} = StreamService.generate_key_pair("RS256")

    signing_key =
      signing_key_fixture(
        app,
        %{"public_key" => public_pem, "private_key" => private_pem}
      )

    {app, signing_key}
  end

  # Stubs the remote connection-info endpoint. `responder` receives the
  # request's "keys" list and returns `{status, body}`.
  defp stub_connection_info(responder) do
    stub_remote(fn conn ->
      {:ok, raw_body, conn} = read_body(conn)
      keys = Jason.decode!(raw_body)["keys"]

      send(
        self(),
        {:remote_request,
         %{
           method: conn.method,
           request_path: conn.request_path,
           x_api_key: get_req_header(conn, "x-api-key"),
           body_keys: keys
         }}
      )

      {status, body} = responder.(keys)

      conn
      |> put_resp_content_type("application/json")
      |> send_resp(status, body)
    end)
  end

  defp connection_info_response(keys) do
    {200,
     Jason.encode!(
       for key <- keys do
         %{
           "key" => key["key"],
           "country_code" => key["country_code"],
           "url" => "https://#{key["key"]}.stream.example.com",
           "cert_hash" => "server-hash"
         }
       end
     )}
  end

  # Registers the self signaling service app and stubs the remote
  # shared-link-connection-credentials endpoint with a canned success
  # echoing the request's shared_link_id and country_code.
  defp stub_signaling_self_app do
    SignalingServicesFixtures.self_app_fixture()

    SignalingServicesFixtures.stub_shared_link_credentials(fn body ->
      {200,
       Jason.encode!(%{
         uri: "ws://signaling.example.com/socket",
         topic: "shared_link_conference:app-id/#{body["shared_link_id"]}",
         token: "the-join-jwt",
         country_code: body["country_code"]
       })}
    end)
  end

  describe "GET /conference/public/shared_link/info/:link_id" do
    test "returns shared link info when authenticated and link exists", %{
      conn: conn,
      phone: phone
    } do
      conn = conn |> log_in(phone)

      shared_link =
        create_shared_link(%{
          phone_id: phone.id,
          name: "Test Link",
          link_id: generate_shared_link_link_id(),
          password_required: false
        })

      conn = get(conn, ~p"/conference/public/shared_link/info/#{shared_link.link_id}")

      response = json_response(conn, 200)

      assert response["link_id"] == shared_link.link_id
      assert response["password_required"] == false
    end

    test "returns shared link info when not authenticated and link exists", %{
      conn: conn,
      phone: phone
    } do
      shared_link =
        create_shared_link(%{
          phone_id: phone.id,
          name: "Test Link",
          link_id: generate_shared_link_link_id(),
          password_required: false
        })

      conn = get(conn, ~p"/conference/public/shared_link/info/#{shared_link.link_id}")

      response = json_response(conn, 200)

      assert response["link_id"] == shared_link.link_id
      assert response["password_required"] == false
    end

    test "returns 404 when shared link does not exist", %{conn: conn} do
      fake_shared_link = "abc123"

      conn = get(conn, ~p"/conference/public/shared_link/info/#{fake_shared_link}")

      assert json_response(conn, 404) == %{"errors" => %{"detail" => "Not Found"}}
    end
  end

  describe "POST /conference/public/shared_link/conference_credentials/:link_id" do
    test "returns conference credentials when password is provided and correct", %{
      conn: conn,
      phone: phone
    } do
      shared_link =
        create_shared_link(%{
          phone_id: phone.id,
          name: "Test Link",
          link_id: generate_shared_link_link_id(),
          password_required: true,
          password: "secret123"
        })

      _self_app = self_app_fixture()
      stub_connection_info(&connection_info_response/1)
      stub_signaling_self_app()

      conn =
        post(
          conn,
          ~p"/conference/public/shared_link/conference_credentials/#{shared_link.link_id}",
          %{
            "password" => "secret123"
          }
        )

      response = json_response(conn, 200)

      assert response["stream_server_video_uri"]
      assert response["stream_server_audio_uri"]
      assert response["stream_server_event_uri"]

      assert response["stream_server_video_server_cert_hash"]
      assert response["stream_server_audio_server_cert_hash"]
      assert response["stream_server_event_server_cert_hash"]

      assert response["participant_id"]
    end

    test "returns conference credentials when password is not required", %{
      conn: conn,
      phone: phone
    } do
      shared_link =
        create_shared_link(%{
          phone_id: phone.id,
          name: "Test Link",
          link_id: generate_shared_link_link_id(),
          password_required: false
        })

      _self_app = self_app_fixture()
      stub_connection_info(&connection_info_response/1)
      stub_signaling_self_app()

      conn =
        post(
          conn,
          ~p"/conference/public/shared_link/conference_credentials/#{shared_link.link_id}",
          %{}
        )

      response = json_response(conn, 200)

      assert response["stream_server_video_uri"]
      assert response["stream_server_audio_uri"]
      assert response["stream_server_event_uri"]

      assert response["stream_server_video_server_cert_hash"]
      assert response["stream_server_audio_server_cert_hash"]
      assert response["stream_server_event_server_cert_hash"]

      assert response["participant_id"]

      assert response["signaling_server_opts"]["uri"] =~ ~r/^ws:\/\/.*$/
      assert response["signaling_server_opts"]["token"]
    end

    test "carries the signaling join opts in signaling_server_opts", %{
      conn: conn,
      phone: phone
    } do
      link_id = generate_shared_link_link_id()

      shared_link =
        create_shared_link(%{
          phone_id: phone.id,
          name: "Test Link",
          link_id: link_id,
          password_required: false
        })

      _self_app = self_app_fixture()
      stub_connection_info(&connection_info_response/1)
      stub_signaling_self_app()

      conn =
        post(
          conn,
          ~p"/conference/public/shared_link/conference_credentials/#{shared_link.link_id}",
          %{}
        )

      response = json_response(conn, 200)

      assert %{
               "uri" => uri,
               "topic" => topic,
               "token" => "the-join-jwt"
             } = response["signaling_server_opts"]

      assert uri == "ws://signaling.example.com/socket"
      assert topic == "shared_link_conference:app-id/#{link_id}"

      assert_received {:remote_request, %{body: _} = signaling_request}

      assert signaling_request.request_path =~
               "/signaling-server-admin/api/application/shared-link-connection-credentials"

      assert signaling_request.x_api_key == ["saak_self_secret"]

      assert signaling_request.body == %{
               "country_code" => "any",
               "shared_link_id" => link_id,
               "participant_id" => response["participant_id"]
             }
    end

    test "maps a missing self signaling app to 503", %{conn: conn, phone: phone} do
      shared_link =
        create_shared_link(%{
          phone_id: phone.id,
          name: "Test Link",
          link_id: generate_shared_link_link_id(),
          password_required: false
        })

      _self_app = self_app_fixture()
      stub_connection_info(&connection_info_response/1)

      conn =
        post(
          conn,
          ~p"/conference/public/shared_link/conference_credentials/#{shared_link.link_id}",
          %{}
        )

      assert json_response(conn, 503) == %{
               "errors" => %{"detail" => "Service Unavailable"}
             }
    end

    test "maps a signaling remote 422 to 422", %{conn: conn, phone: phone} do
      shared_link =
        create_shared_link(%{
          phone_id: phone.id,
          name: "Test Link",
          link_id: generate_shared_link_link_id(),
          password_required: false
        })

      _self_app = self_app_fixture()
      stub_connection_info(&connection_info_response/1)

      SignalingServicesFixtures.self_app_fixture()

      SignalingServicesFixtures.stub_shared_link_credentials(fn _body ->
        {422,
         ~s|{"errors":{"detail":"No signaling server available in \\"any\\"","country_code":"any"}}|}
      end)

      conn =
        post(
          conn,
          ~p"/conference/public/shared_link/conference_credentials/#{shared_link.link_id}",
          %{}
        )

      assert json_response(conn, 422) == %{
               "errors" => %{"detail" => ~s|No signaling server available in "any"|}
             }
    end

    test "resolves connection info for the any wildcard per stream type", %{
      conn: conn,
      phone: phone
    } do
      shared_link =
        create_shared_link(%{
          phone_id: phone.id,
          name: "Test Link",
          link_id: generate_shared_link_link_id(),
          password_required: false
        })

      _self_app = self_app_fixture()
      stub_connection_info(&connection_info_response/1)
      stub_signaling_self_app()

      conn =
        post(
          conn,
          ~p"/conference/public/shared_link/conference_credentials/#{shared_link.link_id}",
          %{}
        )

      assert json_response(conn, 200)

      assert_received {:remote_request, request}
      assert request.method == "POST"
      assert request.request_path =~ "/stream-server-admin/api/application/connection-info"
      assert request.x_api_key == ["aak_self_secret"]

      assert request.body_keys == [
               %{"key" => "#{shared_link.link_id}/audio", "country_code" => "any"},
               %{"key" => "#{shared_link.link_id}/video", "country_code" => "any"},
               %{"key" => "#{shared_link.link_id}/event", "country_code" => "any"}
             ]

      assert_received {:remote_request, %{body: _} = signaling_request}
      assert signaling_request.body["country_code"] == "any"
    end

    test "builds each stream type's uri and cert_hash from its resolved entry", %{
      conn: conn,
      phone: phone
    } do
      shared_link =
        create_shared_link(%{
          phone_id: phone.id,
          name: "Test Link",
          link_id: generate_shared_link_link_id(),
          password_required: false
        })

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

             if key["key"] == "#{shared_link.link_id}/audio" do
               Map.put(entry, "cert_hash", "audio-hash")
             else
               entry
             end
           end
         )}
      end)

      stub_signaling_self_app()

      conn =
        post(
          conn,
          ~p"/conference/public/shared_link/conference_credentials/#{shared_link.link_id}",
          %{}
        )

      response = json_response(conn, 200)

      assert response["stream_server_audio_uri"] =~
               "https://#{shared_link.link_id}/audio.stream.example.com/audio"

      assert response["stream_server_audio_server_cert_hash"] == "audio-hash"
      assert response["stream_server_video_server_cert_hash"] == nil
      assert response["stream_server_event_server_cert_hash"] == nil
    end

    test "maps a remote 422 to 422", %{conn: conn, phone: phone} do
      shared_link =
        create_shared_link(%{
          phone_id: phone.id,
          name: "Test Link",
          link_id: generate_shared_link_link_id(),
          password_required: false
        })

      _self_app = self_app_fixture()

      stub_connection_info(fn _keys ->
        {422, ~s|{"errors":{"detail":"No stream server available","country_codes":["us"]}}|}
      end)

      conn =
        post(
          conn,
          ~p"/conference/public/shared_link/conference_credentials/#{shared_link.link_id}",
          %{}
        )

      assert json_response(conn, 422) == %{
               "errors" => %{"detail" => "No stream server available"}
             }
    end

    test "maps a missing self app to 503", %{conn: conn, phone: phone} do
      shared_link =
        create_shared_link(%{
          phone_id: phone.id,
          name: "Test Link",
          link_id: generate_shared_link_link_id(),
          password_required: false
        })

      conn =
        post(
          conn,
          ~p"/conference/public/shared_link/conference_credentials/#{shared_link.link_id}",
          %{}
        )

      assert json_response(conn, 503) == %{
               "errors" => %{"detail" => "Service Unavailable"}
             }
    end

    test "maps remote errors to 503", %{conn: conn, phone: phone} do
      shared_link =
        create_shared_link(%{
          phone_id: phone.id,
          name: "Test Link",
          link_id: generate_shared_link_link_id(),
          password_required: false
        })

      _self_app = self_app_fixture()

      stub_connection_info(fn _keys ->
        {500, ~s|{"errors":{"detail":"Internal Server Error"}}|}
      end)

      conn =
        post(
          conn,
          ~p"/conference/public/shared_link/conference_credentials/#{shared_link.link_id}",
          %{}
        )

      assert json_response(conn, 503) == %{
               "errors" => %{"detail" => "Service Unavailable"}
             }
    end

    test "stream_server_video_uri and stream_server_audio_uri auth tokens params", %{
      conn: conn,
      phone: phone
    } do
      link_id = generate_shared_link_link_id()

      shared_link =
        create_shared_link(%{
          phone_id: phone.id,
          name: "Test Link",
          link_id: link_id,
          password_required: false
        })

      {app, signing_key} = self_app_fixture()
      stub_connection_info(&connection_info_response/1)
      stub_signaling_self_app()

      conn =
        post(
          conn,
          ~p"/conference/public/shared_link/conference_credentials/#{shared_link.link_id}",
          %{}
        )

      response = json_response(conn, 200)

      assert {:ok,
              %{
                "room_id" => video_room_id,
                "participant_id" => participant_id,
                "custom_params" => %{
                  "connection_type" => "conference",
                  "stream_type" => "video"
                }
              }} =
               AuthTokenTestHelper.parse_and_decode_token_from_uri(
                 response["stream_server_video_uri"],
                 %{public_key: signing_key.public_key, algorithm: signing_key.algorithm}
               )

      assert video_room_id == "conference/video/#{link_id}"
      assert participant_id

      assert {:ok,
              %{
                "room_id" => audio_room_id,
                "participant_id" => ^participant_id,
                "custom_params" => %{
                  "connection_type" => "conference",
                  "stream_type" => "audio"
                }
              }} =
               AuthTokenTestHelper.parse_and_decode_token_from_uri(
                 response["stream_server_audio_uri"],
                 %{public_key: signing_key.public_key, algorithm: signing_key.algorithm}
               )

      assert audio_room_id == "conference/audio/#{link_id}"

      assert {:ok, kid} =
               AuthTokenTestHelper.kid_from_uri(response["stream_server_video_uri"])

      assert kid == "#{app.id}/#{signing_key.key_id}"
    end

    test "returns error when password is required but not provided", %{conn: conn, phone: phone} do
      shared_link =
        create_shared_link(%{
          phone_id: phone.id,
          name: "Test Link",
          link_id: generate_shared_link_link_id(),
          password_required: true,
          password: "secret123"
        })

      conn =
        post(
          conn,
          ~p"/conference/public/shared_link/conference_credentials/#{shared_link.link_id}",
          %{}
        )

      assert json_response(conn, 422) == %{"errors" => %{"detail" => "requires password"}}
    end

    test "returns error when password is incorrect", %{conn: conn, phone: phone} do
      shared_link =
        create_shared_link(%{
          phone_id: phone.id,
          name: "Test Link",
          link_id: generate_shared_link_link_id(),
          password_required: true,
          password: "secret123"
        })

      conn =
        post(
          conn,
          ~p"/conference/public/shared_link/conference_credentials/#{shared_link.link_id}",
          %{
            "password" => "wrongpassword"
          }
        )

      assert json_response(conn, 422) == %{"errors" => %{"detail" => "invalid password"}}
    end

    test "returns 404 when shared link does not exist", %{conn: conn} do
      fake_shared_link = generate_shared_link_link_id()

      conn =
        post(
          conn,
          ~p"/conference/public/shared_link/conference_credentials/#{fake_shared_link}",
          %{}
        )

      assert json_response(conn, 404) == %{"errors" => %{"detail" => "Not Found"}}
    end
  end
end
