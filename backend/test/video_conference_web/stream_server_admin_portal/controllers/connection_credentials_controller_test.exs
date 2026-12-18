defmodule VideoConferenceWeb.StreamServerAdminPortal.Applications.ConnectionCredentialsControllerTest do
  use VideoConferenceWeb.ConnCase, async: false

  import VideoConference.StreamServerAdminPortalFixtures

  alias VideoConference.StreamServerAdminPortal.Applications
  alias VideoConference.StreamServerAdminPortal.AuthToken
  alias VideoConference.StreamServerAdminPortal.StreamServers

  @path "/stream-server-admin/api/application/connection-credentials"

  defp request(conn, secret, params) do
    conn
    |> put_req_header("x-api-key", secret)
    |> put_req_header("content-type", "application/json")
    |> post(@path, Jason.encode!(params))
  end

  defp application_with_secret do
    application = application_fixture()
    {_key, secret} = api_key_with_secret_fixture(application)
    {application, secret}
  end

  defp assigned_server(application, attrs) do
    server = stream_server_fixture(attrs)
    {:ok, _} = StreamServers.assign_application(server.id, application.id)
    server
  end

  defp valid_params(overrides \\ %{}) do
    Map.merge(
      %{
        "participant_id" => 7,
        "keys" => [
          %{"key" => "room-1", "country_code" => "de", "stream_type" => "video"}
        ]
      },
      overrides
    )
  end

  describe "POST /stream-server-admin/api/application/connection-credentials" do
    test "returns a credentials entry per requested key", %{conn: conn} do
      {application, secret} = application_with_secret()
      signing_key = signing_key_fixture()
      de = assigned_server(application, %{"country" => "de", "cert_hash" => "abc123"})
      us = assigned_server(application, %{"country" => "us"})

      conn =
        request(conn, secret, %{
          "participant_id" => 7,
          "keys" => [
            %{"key" => "room-a", "country_code" => "de", "stream_type" => "video"},
            %{"key" => "room-b", "country_code" => "us", "stream_type" => "audio"}
          ]
        })

      assert [
               %{
                 "key" => "room-a",
                 "country_code" => "de",
                 "stream_type" => "video",
                 "cert_hash" => "abc123",
                 "uri" => de_uri,
                 "token" => de_token
               },
               %{
                 "key" => "room-b",
                 "country_code" => "us",
                 "stream_type" => "audio",
                 "uri" => us_uri,
                 "token" => us_token
               }
             ] = json_response(conn, 200)

      assert de_uri == "https://" <> de.host <> "?auth_token=" <> de_token
      assert us_uri == "https://" <> us.host <> "?auth_token=" <> us_token

      for {token, room_id, stream_type, host} <- [
            {de_token, "room-a", "video", de.host},
            {us_token, "room-b", "audio", us.host}
          ] do
        assert {:ok, header} = Joken.peek_header(token)
        assert header["kid"] == signing_key.id
        assert header["alg"] == signing_key.algorithm

        assert {:ok, claims} = AuthToken.verify_token(token, signing_key)
        assert claims["room_id"] == room_id
        assert claims["stream_type"] == stream_type
        assert claims["participant_id"] == 7
        assert claims["application_id"] == application.id
        assert claims["host"] == host
        assert (claims["exp"] - Joken.current_time()) in 7100..7200
      end
    end

    test "omits cert_hash when the selected server has none", %{conn: conn} do
      {application, secret} = application_with_secret()
      _signing_key = signing_key_fixture()
      _de = assigned_server(application, %{"country" => "de"})

      conn = request(conn, secret, valid_params())

      assert [entry] = json_response(conn, 200)
      refute Map.has_key?(entry, "cert_hash")
    end

    test "normalizes the country code", %{conn: conn} do
      {application, secret} = application_with_secret()
      _signing_key = signing_key_fixture()
      _us = assigned_server(application, %{"country" => "us"})

      conn =
        request(conn, secret, %{
          "participant_id" => 7,
          "keys" => [
            %{"key" => "a", "country_code" => "US", "stream_type" => "video"},
            %{"key" => "b", "country_code" => "Us", "stream_type" => "video"}
          ]
        })

      assert [%{"country_code" => "us"}, %{"country_code" => "us"}] =
               json_response(conn, 200)
    end

    test "resolves \"any\" against the whole assigned pool", %{conn: conn} do
      {application, secret} = application_with_secret()
      _signing_key = signing_key_fixture()

      servers = [
        assigned_server(application, %{"country" => "de"}),
        assigned_server(application, %{"country" => "us"}),
        assigned_server(application, %{"name" => "no-country"})
      ]

      hosts = Enum.map(servers, & &1.host)

      conn =
        request(conn, secret, %{
          "participant_id" => 7,
          "keys" => [
            %{"key" => "a", "country_code" => "ANY", "stream_type" => "any"}
          ]
        })

      assert [%{"country_code" => "any", "uri" => uri}] = json_response(conn, 200)
      assert "https://" <> host = String.split(uri, "?auth_token=") |> hd()
      assert host in hosts
    end

    test "resolves the same key to the same server across stream types", %{conn: conn} do
      {application, secret} = application_with_secret()
      _signing_key = signing_key_fixture()
      _de = assigned_server(application, %{"country" => "de"})

      conn =
        request(conn, secret, %{
          "participant_id" => 7,
          "keys" => [
            %{"key" => "same", "country_code" => "de", "stream_type" => "video"},
            %{"key" => "same", "country_code" => "de", "stream_type" => "audio"}
          ]
        })

      assert [
               %{"stream_type" => "video", "uri" => video_uri},
               %{"stream_type" => "audio", "uri" => audio_uri}
             ] =
               json_response(conn, 200)

      assert String.split(video_uri, "?auth_token=") |> hd() ==
               String.split(audio_uri, "?auth_token=") |> hd()
    end

    test "rejects a request without an X-API-Key header", %{conn: conn} do
      conn = post(conn, @path, valid_params())

      assert json_response(conn, 401) == %{"errors" => %{"detail" => "Unauthorized"}}
    end

    test "rejects a valid stream server (ssak_) credential", %{conn: conn} do
      {_key, ssak_secret} = stream_server_api_key_with_secret_fixture(stream_server_fixture())

      conn = request(conn, ssak_secret, valid_params())

      assert json_response(conn, 401) == %{"errors" => %{"detail" => "Unauthorized"}}
    end

    test "rejects a disabled application", %{conn: conn} do
      {application, secret} = application_with_secret()
      {:ok, _} = Applications.disable_application(application.id)

      conn = request(conn, secret, valid_params())

      assert json_response(conn, 401) == %{"errors" => %{"detail" => "Unauthorized"}}
    end

    test "rejects a disabled application credential", %{conn: conn} do
      application = application_fixture()
      {key, secret} = api_key_with_secret_fixture(application)
      {:ok, _} = Applications.disable_api_key(key.id)

      conn = request(conn, secret, valid_params())

      assert json_response(conn, 401)
    end

    test "rejects a malformed body", %{conn: _conn} do
      {_application, secret} = application_with_secret()
      _signing_key = signing_key_fixture()

      entry = %{"key" => "a", "country_code" => "de", "stream_type" => "video"}

      for params <- [
            %{},
            %{"participant_id" => 7},
            %{"keys" => [entry]},
            valid_params(%{"participant_id" => "7"}),
            valid_params(%{"participant_id" => 7.0}),
            valid_params(%{"participant_id" => nil}),
            valid_params(%{"keys" => "de"}),
            valid_params(%{"keys" => %{"key" => "a"}}),
            valid_params(%{"keys" => []}),
            valid_params(%{"keys" => [nil]}),
            valid_params(%{"keys" => [1]}),
            valid_params(%{"keys" => [entry |> Map.delete("key")]}),
            valid_params(%{"keys" => [entry |> Map.delete("country_code")]}),
            valid_params(%{"keys" => [entry |> Map.delete("stream_type")]}),
            valid_params(%{"keys" => [%{entry | "key" => ""}]}),
            valid_params(%{"keys" => [%{entry | "key" => 1}]}),
            valid_params(%{"keys" => [%{entry | "key" => String.duplicate("a", 65)}]}),
            valid_params(%{"keys" => [%{entry | "country_code" => "usa"}]}),
            valid_params(%{"keys" => [%{entry | "country_code" => "aa"}]}),
            valid_params(%{"keys" => [%{entry | "country_code" => "d"}]}),
            valid_params(%{"keys" => [%{entry | "country_code" => 1}]}),
            valid_params(%{"keys" => [%{entry | "stream_type" => "screen"}]}),
            valid_params(%{"keys" => [%{entry | "stream_type" => 1}]}),
            valid_params(%{
              "keys" => [entry | List.duplicate(%{entry | "key" => "b"}, 4)]
            })
          ] do
        conn =
          Phoenix.ConnTest.build_conn()
          |> request(secret, params)

        assert json_response(conn, 400) == %{"errors" => %{"detail" => "Bad Request"}}
      end
    end

    test "accepts a key of exactly 64 characters", %{conn: conn} do
      {application, secret} = application_with_secret()
      _signing_key = signing_key_fixture()
      _de = assigned_server(application, %{"country" => "de"})

      key = String.duplicate("a", 64)

      conn =
        request(conn, secret, %{
          "participant_id" => 7,
          "keys" => [
            %{"key" => key, "country_code" => "de", "stream_type" => "video"}
          ]
        })

      assert [%{"key" => ^key}] = json_response(conn, 200)
    end

    test "returns 422 naming the codes with no assigned server", %{conn: conn} do
      {application, secret} = application_with_secret()
      _signing_key = signing_key_fixture()
      _us = assigned_server(application, %{"country" => "us"})

      conn =
        request(conn, secret, %{
          "participant_id" => 7,
          "keys" => [
            %{"key" => "a", "country_code" => "us", "stream_type" => "video"},
            %{"key" => "b", "country_code" => "de", "stream_type" => "video"},
            %{"key" => "c", "country_code" => "de", "stream_type" => "audio"},
            %{"key" => "d", "country_code" => "fr", "stream_type" => "any"}
          ]
        })

      assert %{"errors" => %{"detail" => "No stream server available", "country_codes" => codes}} =
               json_response(conn, 422)

      assert Enum.sort(codes) == ["de", "fr"]
    end

    test "returns 422 naming \"any\" when nothing is assigned", %{conn: conn} do
      {_application, secret} = application_with_secret()
      _signing_key = signing_key_fixture()

      conn =
        request(conn, secret, %{
          "participant_id" => 7,
          "keys" => [
            %{"key" => "a", "country_code" => "any", "stream_type" => "video"}
          ]
        })

      assert json_response(conn, 422) == %{
               "errors" => %{
                 "detail" => "No stream server available",
                 "country_codes" => ["any"]
               }
             }
    end

    test "returns 503 when no signing key is usable", %{conn: conn} do
      {application, secret} = application_with_secret()
      _de = assigned_server(application, %{"country" => "de"})

      conn = request(conn, secret, valid_params())

      assert json_response(conn, 503) == %{
               "errors" => %{"detail" => "Service Unavailable"}
             }
    end
  end
end
