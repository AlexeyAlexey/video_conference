defmodule VideoConferenceWeb.SignalingServerAdminPortal.Applications.SharedLinkConnectionCredentialsControllerTest do
  use VideoConferenceWeb.ConnCase, async: false

  import VideoConference.SignalingServerAdminPortalFixtures

  alias VideoConference.SignalingServerAdminPortal.Applications
  alias VideoConference.SignalingServerAdminPortal.AuthToken
  alias VideoConference.SignalingServerAdminPortal.SignalingServers

  @path "/signaling-server-admin/api/application/shared-link-connection-credentials"

  defp request(conn, secret, params) do
    conn
    |> put_req_header("x-api-key", secret)
    |> put_req_header("content-type", "application/json")
    |> post(@path, Jason.encode!(params))
  end

  defp application_with_secret(attrs \\ %{}) do
    application = application_fixture(attrs)
    {_key, secret} = application_api_key_with_secret_fixture(application)
    {application, secret}
  end

  defp assigned_server(application, attrs) do
    server = signaling_server_fixture(attrs)
    {:ok, _} = SignalingServers.assign_application(server.id, application.id)
    server
  end

  defp valid_params(overrides \\ %{}) do
    Map.merge(
      %{
        "country_code" => "de",
        "shared_link_id" => "link123",
        "participant_id" => 7
      },
      overrides
    )
  end

  describe "POST /signaling-server-admin/api/application/shared-link-connection-credentials" do
    test "returns the uri, topic, token and country code", %{conn: conn} do
      {application, secret} = application_with_secret()
      signing_key = signing_key_fixture()
      server = assigned_server(application, %{"country" => "de"})

      conn = request(conn, secret, valid_params())

      assert %{
               "uri" => uri,
               "topic" => topic,
               "token" => token,
               "country_code" => "de"
             } = json_response(conn, 200)

      assert uri == "wss://" <> server.host <> "/socket"
      assert topic == "shared_link_conference:" <> application.id <> "/link123"

      assert {:ok, header} = Joken.peek_header(token)
      assert header["kid"] == signing_key.id
      assert header["alg"] == signing_key.algorithm

      assert {:ok, claims} = AuthToken.verify_token(token, signing_key)
      assert claims["topic_prefix"] == "shared_link_conference"
      assert claims["topic_postfix"] == application.id <> "/link123"
      assert claims["shared_link_id"] == "link123"
      assert claims["participant_id"] == 7
      assert claims["application_id"] == application.id
      assert claims["host"] == server.host
      assert (claims["exp"] - Joken.current_time()) in 3500..3600
    end

    test "normalizes the country code", %{conn: conn} do
      {application, secret} = application_with_secret()
      _signing_key = signing_key_fixture()
      _server = assigned_server(application, %{"country" => "us"})

      conn = request(conn, secret, valid_params(%{"country_code" => "US"}))

      assert %{"country_code" => "us"} = json_response(conn, 200)
    end

    test "resolves \"any\" against the whole assigned pool", %{conn: conn} do
      {application, secret} = application_with_secret()
      _signing_key = signing_key_fixture()

      servers = [
        assigned_server(application, %{"country" => "de"}),
        assigned_server(application, %{"country" => "us"}),
        assigned_server(application, %{"name" => "no-country"})
      ]

      uris = Enum.map(servers, &("wss://" <> &1.host <> "/socket"))

      conn = request(conn, secret, valid_params(%{"country_code" => "any"}))

      assert %{"country_code" => "any", "uri" => uri} = json_response(conn, 200)
      assert uri in uris
    end

    test "rejects a request without an X-API-Key header", %{conn: conn} do
      conn = post(conn, @path, valid_params())

      assert json_response(conn, 401) == %{"errors" => %{"detail" => "Unauthorized"}}
    end

    test "rejects a valid signaling server (sigak_) credential", %{conn: conn} do
      {_key, sigak_secret} =
        signaling_server_api_key_with_secret_fixture(signaling_server_fixture())

      conn = request(conn, sigak_secret, valid_params())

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
      {key, secret} = application_api_key_with_secret_fixture(application)
      {:ok, _} = Applications.disable_api_key(key.id)

      conn = request(conn, secret, valid_params())

      assert json_response(conn, 401)
    end

    test "rejects an application bound to another channel", %{conn: conn} do
      {_application, secret} =
        application_with_secret(%{"channel_name" => "phone_call"})

      _signing_key = signing_key_fixture()

      conn = request(conn, secret, valid_params())

      assert json_response(conn, 422) == %{
               "errors" => %{"detail" => "Unsupported channel"}
             }
    end

    test "rejects a malformed body", %{conn: _conn} do
      {_application, secret} = application_with_secret()
      _signing_key = signing_key_fixture()

      for params <- [
            %{},
            %{"country_code" => "de"},
            valid_params() |> Map.delete("country_code"),
            valid_params() |> Map.delete("shared_link_id"),
            valid_params() |> Map.delete("participant_id"),
            valid_params(%{"country_code" => 1}),
            valid_params(%{"shared_link_id" => ""}),
            valid_params(%{"shared_link_id" => 1}),
            valid_params(%{"participant_id" => "7"})
          ] do
        conn =
          Phoenix.ConnTest.build_conn()
          |> request(secret, params)

        assert json_response(conn, 400) == %{"errors" => %{"detail" => "Bad Request"}}
      end
    end

    test "rejects a shared_link_id longer than 64 characters", %{conn: conn} do
      {_application, secret} = application_with_secret()
      _signing_key = signing_key_fixture()

      conn =
        request(
          conn,
          secret,
          valid_params(%{"shared_link_id" => String.duplicate("a", 65)})
        )

      assert json_response(conn, 400) == %{"errors" => %{"detail" => "Bad Request"}}
    end

    test "accepts a shared_link_id of exactly 64 characters", %{conn: conn} do
      {application, secret} = application_with_secret()
      _signing_key = signing_key_fixture()
      _server = assigned_server(application, %{"country" => "de"})

      link_id = String.duplicate("a", 64)

      conn = request(conn, secret, valid_params(%{"shared_link_id" => link_id}))

      assert %{"topic" => topic} = json_response(conn, 200)
      assert topic == "shared_link_conference:#{application.id}/#{link_id}"
    end

    test "returns 422 naming the code with no assigned server", %{conn: conn} do
      {application, secret} = application_with_secret()
      _signing_key = signing_key_fixture()
      _us = assigned_server(application, %{"country" => "us"})

      conn = request(conn, secret, valid_params())

      assert json_response(conn, 422) == %{
               "errors" => %{
                 "detail" => "No signaling server available in \"de\"",
                 "country_code" => "de"
               }
             }
    end

    test "returns 422 naming \"any\" when nothing is assigned", %{conn: conn} do
      {_application, secret} = application_with_secret()
      _signing_key = signing_key_fixture()

      conn = request(conn, secret, valid_params(%{"country_code" => "any"}))

      assert json_response(conn, 422) == %{
               "errors" => %{
                 "detail" => "No signaling server available in \"any\"",
                 "country_code" => "any"
               }
             }
    end

    test "returns 503 when no signing key is usable", %{conn: conn} do
      {application, secret} = application_with_secret()
      _server = assigned_server(application, %{"country" => "de"})

      conn = request(conn, secret, valid_params())

      assert json_response(conn, 503) == %{
               "errors" => %{"detail" => "Service Unavailable"}
             }
    end
  end
end
