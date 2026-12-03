defmodule VideoConferenceWeb.StreamServerAdminPortal.Applications.ConnectionInfoControllerTest do
  use VideoConferenceWeb.ConnCase, async: false

  import VideoConference.StreamServerAdminPortalFixtures

  alias VideoConference.StreamServerAdminPortal.Applications
  alias VideoConference.StreamServerAdminPortal.StreamServers

  @path "/stream-server-admin/api/application/connection-info"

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

  defp assigned_server(application, attrs, load \\ 0) do
    server = stream_server_fixture(attrs)
    {:ok, server} = StreamServers.update_stream_server_load(server.id, load)
    {:ok, _} = StreamServers.assign_application(server.id, application.id)
    server
  end

  describe "POST /stream-server-admin/api/application/connection-info" do
    test "returns a connection info entry per requested key", %{conn: conn} do
      {application, secret} = application_with_secret()
      server = assigned_server(application, %{"country" => "de", "cert_hash" => "abc123"})

      conn =
        request(conn, secret, %{
          "keys" => [%{"key" => "room-a", "country_code" => "de"}]
        })

      assert json_response(conn, 200) == [
               %{
                 "key" => "room-a",
                 "country_code" => "de",
                 "url" => "https://" <> server.host,
                 "cert_hash" => "abc123"
               }
             ]
    end

    test "preserves request order and echoes each key", %{conn: conn} do
      {application, secret} = application_with_secret()
      de = assigned_server(application, %{"country" => "de"})
      us = assigned_server(application, %{"country" => "us"})

      conn =
        request(conn, secret, %{
          "keys" => [
            %{"key" => "room-b", "country_code" => "us"},
            %{"key" => "room-a", "country_code" => "de"}
          ]
        })

      assert json_response(conn, 200) == [
               %{"key" => "room-b", "country_code" => "us", "url" => "https://" <> us.host},
               %{"key" => "room-a", "country_code" => "de", "url" => "https://" <> de.host}
             ]
    end

    test "the same key resolves to the same server across requests", %{conn: conn} do
      {application, secret} = application_with_secret()

      for _ <- 1..3, do: assigned_server(application, %{"country" => "de"})

      body = %{"keys" => [%{"key" => "pinned", "country_code" => "de"}]}

      first = json_response(request(conn, secret, body), 200)

      assert [_entry] = first

      for _ <- 1..3 do
        assert json_response(request(build_conn(), secret, body), 200) == first
      end
    end

    test "the same key resolves from each country's own pool", %{conn: conn} do
      {application, secret} = application_with_secret()
      de = assigned_server(application, %{"country" => "de"})
      us = assigned_server(application, %{"country" => "us"})

      de_conn =
        request(conn, secret, %{"keys" => [%{"key" => "room", "country_code" => "de"}]})

      us_conn =
        request(build_conn(), secret, %{
          "keys" => [%{"key" => "room", "country_code" => "us"}]
        })

      assert json_response(de_conn, 200) == [
               %{"key" => "room", "country_code" => "de", "url" => "https://" <> de.host}
             ]

      assert json_response(us_conn, 200) == [
               %{"key" => "room", "country_code" => "us", "url" => "https://" <> us.host}
             ]
    end

    test "resolves \"any\" entries from the whole assigned pool", %{conn: _conn} do
      {application, secret} = application_with_secret()

      servers = [
        assigned_server(application, %{"country" => "de"}),
        assigned_server(application, %{"country" => "us"}),
        assigned_server(application, %{"name" => "no-country"})
      ]

      urls = servers |> Enum.map(&("https://" <> &1.host)) |> Enum.sort()

      info =
        Enum.flat_map(0..4, fn round ->
          keys =
            for i <- 1..4,
                do: %{"key" => "key-#{round * 4 + i}", "country_code" => "any"}

          json_response(request(build_conn(), secret, %{"keys" => keys}), 200)
        end)

      assert Enum.all?(info, &(&1["country_code"] == "any"))
      assert info |> Enum.map(& &1["url"]) |> Enum.uniq() |> Enum.sort() == urls
    end

    test "resolves \"any\" to a server without a country", %{conn: conn} do
      {application, secret} = application_with_secret()
      server = assigned_server(application, %{"name" => "no-country"})

      conn = request(conn, secret, %{"keys" => [%{"key" => "a", "country_code" => "any"}]})

      assert json_response(conn, 200) == [
               %{"key" => "a", "country_code" => "any", "url" => "https://" <> server.host}
             ]
    end

    test "the \"any\" wildcard is case insensitive", %{conn: conn} do
      {application, secret} = application_with_secret()
      de = assigned_server(application, %{"country" => "de"})

      conn =
        request(conn, secret, %{
          "keys" => [
            %{"key" => "a", "country_code" => "ANY"},
            %{"key" => "b", "country_code" => "Any"}
          ]
        })

      assert json_response(conn, 200) == [
               %{"key" => "a", "country_code" => "any", "url" => "https://" <> de.host},
               %{"key" => "b", "country_code" => "any", "url" => "https://" <> de.host}
             ]
    end

    test "returns 422 naming \"any\" when nothing is assigned", %{conn: conn} do
      {_application, secret} = application_with_secret()

      conn = request(conn, secret, %{"keys" => [%{"key" => "a", "country_code" => "any"}]})

      assert json_response(conn, 422) == %{
               "errors" => %{
                 "detail" => "No stream server available",
                 "country_codes" => ["any"]
               }
             }
    end

    test "rejects a request without an X-API-Key header", %{conn: conn} do
      conn = post(conn, @path, %{"keys" => [%{"key" => "a", "country_code" => "de"}]})

      assert json_response(conn, 401) == %{"errors" => %{"detail" => "Unauthorized"}}
    end

    test "rejects a valid stream server (ssak_) credential", %{conn: conn} do
      {_key, ssak_secret} = stream_server_api_key_with_secret_fixture(stream_server_fixture())

      conn =
        request(conn, ssak_secret, %{
          "keys" => [%{"key" => "a", "country_code" => "de"}]
        })

      assert json_response(conn, 401) == %{"errors" => %{"detail" => "Unauthorized"}}
    end

    test "rejects a disabled application credential", %{conn: conn} do
      application = application_fixture()
      {key, secret} = api_key_with_secret_fixture(application)
      {:ok, _} = Applications.disable_api_key(key.id)

      conn =
        request(conn, secret, %{"keys" => [%{"key" => "a", "country_code" => "de"}]})

      assert json_response(conn, 401)
    end

    test "rejects a disabled application", %{conn: conn} do
      {application, secret} = application_with_secret()
      {:ok, _} = Applications.disable_application(application.id)

      conn =
        request(conn, secret, %{"keys" => [%{"key" => "a", "country_code" => "de"}]})

      assert json_response(conn, 401) == %{"errors" => %{"detail" => "Unauthorized"}}
    end

    test "rejects a malformed or missing keys body" do
      {_application, secret} = application_with_secret()

      for params <- [
            %{},
            %{"keys" => "de"},
            %{"keys" => %{"key" => "a"}},
            %{"keys" => []},
            %{"keys" => [nil]},
            %{"keys" => [1]},
            %{"keys" => [%{"country_code" => "de"}]},
            %{"keys" => [%{"key" => "a"}]},
            %{"keys" => [%{"key" => "", "country_code" => "de"}]},
            %{"keys" => [%{"key" => 1, "country_code" => "de"}]},
            %{"keys" => [%{"key" => "a", "country_code" => 1}]},
            %{"keys" => [%{"key" => "a", "country_code" => nil}]},
            %{"keys" => [%{"key" => "a", "country_code" => "usa"}]},
            %{"keys" => [%{"key" => "a", "country_code" => "d"}]},
            %{"keys" => [%{"key" => "a", "country_code" => "d1"}]},
            %{
              "keys" => [
                %{"key" => "a", "country_code" => "de"}
                | List.duplicate(%{"key" => "b", "country_code" => "us"}, 4)
              ]
            }
          ] do
        conn =
          Phoenix.ConnTest.build_conn()
          |> request(secret, params)

        assert json_response(conn, 400) == %{"errors" => %{"detail" => "Bad Request"}}
      end
    end

    test "accepts duplicate key values", %{conn: conn} do
      {application, secret} = application_with_secret()
      de = assigned_server(application, %{"country" => "de"})
      us = assigned_server(application, %{"country" => "us"})

      conn =
        request(conn, secret, %{
          "keys" => [
            %{"key" => "same", "country_code" => "de"},
            %{"key" => "same", "country_code" => "us"}
          ]
        })

      assert json_response(conn, 200) == [
               %{
                 "key" => "same",
                 "country_code" => "de",
                 "url" => "https://" <> de.host
               },
               %{
                 "key" => "same",
                 "country_code" => "us",
                 "url" => "https://" <> us.host
               }
             ]
    end

    test "accepts up to 4 keys", %{conn: conn} do
      {application, secret} = application_with_secret()
      server = assigned_server(application, %{"country" => "de"})

      keys = for i <- 1..4, do: %{"key" => "key-#{i}", "country_code" => "de"}

      conn = request(conn, secret, %{"keys" => keys})

      assert json_response(conn, 200) ==
               Enum.map(keys, fn key ->
                 %{
                   "key" => key["key"],
                   "country_code" => "de",
                   "url" => "https://" <> server.host
                 }
               end)
    end

    test "country codes are case insensitive", %{conn: conn} do
      {application, secret} = application_with_secret()
      de = assigned_server(application, %{"country" => "de"})
      us = assigned_server(application, %{"country" => "us"})

      conn =
        request(conn, secret, %{
          "keys" => [
            %{"key" => "a", "country_code" => "US"},
            %{"key" => "b", "country_code" => "De"}
          ]
        })

      assert json_response(conn, 200) == [
               %{"key" => "a", "country_code" => "us", "url" => "https://" <> us.host},
               %{"key" => "b", "country_code" => "de", "url" => "https://" <> de.host}
             ]
    end

    test "returns 422 naming the codes with no assigned server", %{conn: conn} do
      {application, secret} = application_with_secret()
      _us = assigned_server(application, %{"country" => "us"})

      conn =
        request(conn, secret, %{
          "keys" => [
            %{"key" => "a", "country_code" => "us"},
            %{"key" => "b", "country_code" => "de"},
            %{"key" => "c", "country_code" => "de"},
            %{"key" => "d", "country_code" => "fr"}
          ]
        })

      assert %{"errors" => %{"detail" => "No stream server available", "country_codes" => codes}} =
               json_response(conn, 422)

      assert Enum.sort(codes) == ["de", "fr"]
    end

    test "returns 422 when no servers are assigned at all", %{conn: conn} do
      {_application, secret} = application_with_secret()

      conn =
        request(conn, secret, %{"keys" => [%{"key" => "a", "country_code" => "de"}]})

      assert json_response(conn, 422) == %{
               "errors" => %{
                 "detail" => "No stream server available",
                 "country_codes" => ["de"]
               }
             }
    end

    test "omits cert_hash when the selected server has none", %{conn: conn} do
      {application, secret} = application_with_secret()
      server = assigned_server(application, %{"country" => "de"})

      conn =
        request(conn, secret, %{"keys" => [%{"key" => "a", "country_code" => "de"}]})

      assert [%{"country_code" => "de"} = info] = json_response(conn, 200)
      assert info == %{"key" => "a", "country_code" => "de", "url" => "https://" <> server.host}
      refute Map.has_key?(info, "cert_hash")
    end
  end

  describe "GET /stream-server-admin/api/application/available-countries" do
    @available_countries_path "/stream-server-admin/api/application/available-countries"

    defp available_countries_request(conn, secret) do
      conn
      |> put_req_header("x-api-key", secret)
      |> get(@available_countries_path)
    end

    test "returns the sorted unique country codes of assigned servers", %{conn: conn} do
      {application, secret} = application_with_secret()
      other = application_fixture()

      _us = assigned_server(application, %{"country" => "us"})
      _de = assigned_server(application, %{"country" => "de"}, 90)
      _gb = assigned_server(application, %{"country" => "gb"})
      _de_dup = assigned_server(application, %{"country" => "de"})
      _no_country = assigned_server(application, %{"name" => "no-country"})

      {:ok, _} =
        StreamServers.assign_application(stream_server_fixture(%{"country" => "fr"}).id, other.id)

      conn = available_countries_request(conn, secret)

      assert json_response(conn, 200) == [
               %{"country_code" => "de"},
               %{"country_code" => "gb"},
               %{"country_code" => "us"}
             ]
    end

    test "returns [] when the application has no assigned servers", %{conn: conn} do
      {_application, secret} = application_with_secret()

      conn = available_countries_request(conn, secret)

      assert json_response(conn, 200) == []
    end

    test "rejects a valid stream server (ssak_) credential", %{conn: conn} do
      {_key, ssak_secret} = stream_server_api_key_with_secret_fixture(stream_server_fixture())

      conn = available_countries_request(conn, ssak_secret)

      assert json_response(conn, 401) == %{"errors" => %{"detail" => "Unauthorized"}}
    end

    test "rejects a disabled application", %{conn: conn} do
      {application, secret} = application_with_secret()
      {:ok, _} = Applications.disable_application(application.id)

      conn = available_countries_request(conn, secret)

      assert json_response(conn, 401) == %{"errors" => %{"detail" => "Unauthorized"}}
    end
  end
end
