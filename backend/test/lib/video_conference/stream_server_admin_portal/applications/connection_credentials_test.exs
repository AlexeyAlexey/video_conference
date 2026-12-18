defmodule VideoConference.StreamServerAdminPortal.Applications.ConnectionCredentialsTest do
  use VideoConference.DataCase, async: false

  import VideoConference.StreamServerAdminPortalFixtures

  alias VideoConference.StreamServerAdminPortal.Applications
  alias VideoConference.StreamServerAdminPortal.Applications.ConnectionCredentials
  alias VideoConference.StreamServerAdminPortal.AuthToken
  alias VideoConference.StreamServerAdminPortal.SigningKeys
  alias VideoConference.StreamServerAdminPortal.StreamServers

  defp assign(server, application) do
    {:ok, _} = StreamServers.assign_application(server.id, application.id)
    server
  end

  defp credentials(application, overrides \\ []) do
    opts =
      Keyword.merge(
        [
          application_id: application.id,
          keys: [%{key: "room-1", country_code: "de", stream_type: "video"}],
          participant_id: 7,
          exp: Joken.current_time() + 3600
        ],
        overrides
      )

    Applications.connection_credentials(
      application_id: opts[:application_id],
      keys: opts[:keys],
      participant_id: opts[:participant_id],
      exp: opts[:exp]
    )
  end

  describe "connection_credentials/1" do
    test "returns the uri, cert_hash and join token per entry in request order" do
      application = application_fixture()
      signing_key = signing_key_fixture()

      de =
        %{"country" => "de", "cert_hash" => "abc"}
        |> stream_server_fixture()
        |> assign(application)

      us =
        %{"country" => "us"}
        |> stream_server_fixture()
        |> assign(application)

      exp = Joken.current_time() + 3600

      assert {:ok, credentials} =
               credentials(application,
                 keys: [
                   %{key: "room-a", country_code: "DE", stream_type: "video"},
                   %{"key" => "room-b", "country_code" => "us", "stream_type" => "audio"}
                 ],
                 participant_id: 7,
                 exp: exp
               )

      assert [
               %{
                 key: "room-a",
                 country_code: "de",
                 stream_type: "video",
                 cert_hash: "abc",
                 uri: de_uri,
                 token: de_token
               },
               %{
                 key: "room-b",
                 country_code: "us",
                 stream_type: "audio",
                 uri: us_uri,
                 token: us_token
               }
             ] = credentials

      assert de_uri == "https://" <> de.host <> "?auth_token=" <> de_token
      assert us_uri == "https://" <> us.host <> "?auth_token=" <> us_token
      refute Map.has_key?(Enum.at(credentials, 1), :cert_hash)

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
        assert claims["exp"] == exp
      end
    end

    test "the same key always resolves to the same server" do
      application = application_fixture()
      _signing_key = signing_key_fixture()

      for _ <- 1..3,
          do: stream_server_fixture(%{"country" => "de"}) |> assign(application)

      keys = [%{key: "pinned", country_code: "de", stream_type: "video"}]

      assert {:ok, [first]} = credentials(application, keys: keys)

      for _ <- 1..5 do
        # The join token differs per call (jti); the resolution is stable.
        assert {:ok, [same]} = credentials(application, keys: keys)
        assert same.key == first.key
        assert same.country_code == first.country_code
        assert same.stream_type == first.stream_type
        assert same.uri =~ "https://"

        assert String.split(same.uri, "?auth_token=") |> hd() ==
                 String.split(first.uri, "?auth_token=") |> hd()
      end
    end

    test "different participants of a key land on the same server" do
      application = application_fixture()
      _signing_key = signing_key_fixture()

      for _ <- 1..3,
          do: stream_server_fixture(%{"country" => "de"}) |> assign(application)

      keys = [%{key: "room", country_code: "de", stream_type: "any"}]

      assert {:ok, [%{uri: uri}]} = credentials(application, keys: keys, participant_id: 1)
      assert {:ok, [%{uri: uri_2}]} = credentials(application, keys: keys, participant_id: 2)

      assert String.split(uri_2, "?auth_token=") |> hd() ==
               String.split(uri, "?auth_token=") |> hd()
    end

    test "\"any\" resolves against the whole assigned pool including country-less servers" do
      application = application_fixture()
      _signing_key = signing_key_fixture()

      servers =
        for attrs <- [%{"country" => "de"}, %{"country" => "us"}, %{}],
            do: stream_server_fixture(attrs) |> assign(application)

      hosts = Enum.map(servers, & &1.host)

      keys = for i <- 1..30, do: %{key: "key-#{i}", country_code: "any", stream_type: "any"}

      assert {:ok, credentials} = credentials(application, keys: keys)

      assert Enum.all?(credentials, &(&1.country_code == "any"))

      resolved_hosts =
        Enum.map(credentials, fn %{uri: uri} ->
          "https://" <> host = String.split(uri, "?auth_token=") |> hd()
          host
        end)

      assert Enum.all?(resolved_hosts, &(&1 in hosts))
      assert length(Enum.uniq(resolved_hosts)) > 1
    end

    test "\"any\" resolves to a server without a country" do
      application = application_fixture()
      _signing_key = signing_key_fixture()
      server = stream_server_fixture() |> assign(application)

      assert {:ok, [credentials]} =
               credentials(application,
                 keys: [%{key: "a", country_code: "ANY", stream_type: "video"}]
               )

      assert credentials.country_code == "any"
      assert credentials.uri =~ "https://" <> server.host <> "?auth_token="
    end

    test "returns {:error, :unprocessable_entity, codes} for unsatisfiable countries" do
      application = application_fixture()
      _signing_key = signing_key_fixture()
      _us = stream_server_fixture(%{"country" => "us"}) |> assign(application)

      assert {:error, :unprocessable_entity, ["de", "fr"]} =
               credentials(application,
                 keys: [
                   %{key: "a", country_code: "us", stream_type: "video"},
                   %{key: "b", country_code: "de", stream_type: "video"},
                   %{key: "c", country_code: "de", stream_type: "audio"},
                   %{key: "d", country_code: "fr", stream_type: "any"}
                 ]
               )
    end

    test "\"any\" is unsatisfiable when nothing is assigned" do
      application = application_fixture()
      _signing_key = signing_key_fixture()

      assert {:error, :unprocessable_entity, ["any"]} =
               credentials(application,
                 keys: [%{key: "a", country_code: "any", stream_type: "video"}]
               )
    end

    test "returns {:error, :service_unavailable} when there is no usable signing key" do
      application = application_fixture()
      _de = stream_server_fixture(%{"country" => "de"}) |> assign(application)

      assert {:error, :service_unavailable} = credentials(application)
    end

    test "a disabled or deleted signing key is not usable" do
      application = application_fixture()
      _de = stream_server_fixture(%{"country" => "de"}) |> assign(application)

      key = signing_key_fixture()
      {:ok, _} = SigningKeys.disable_signing_key(key)

      assert {:error, :service_unavailable} = credentials(application)

      {:ok, _} = SigningKeys.delete_signing_key(signing_key_fixture())

      assert {:error, :service_unavailable} = credentials(application)
    end

    test "returns {:error, :invalid_keys} for a malformed entry" do
      application = application_fixture()
      _signing_key = signing_key_fixture()
      _us = stream_server_fixture(%{"country" => "us"}) |> assign(application)

      valid = %{key: "a", country_code: "us", stream_type: "video"}
      max_key = String.duplicate("a", ConnectionCredentials.key_max_length())

      for keys <- [
            [%{valid | key: ""}],
            [%{valid | key: 1}],
            [%{valid | key: max_key <> "a"}],
            [%{valid | country_code: "usa"}],
            [%{valid | country_code: "u1"}],
            [%{valid | country_code: "aa"}],
            [%{valid | country_code: 1}],
            [%{valid | country_code: nil}],
            [%{valid | stream_type: "screen"}],
            [%{valid | stream_type: "Video"}],
            [%{valid | stream_type: 1}],
            [%{key: "a", country_code: "us"}],
            [%{key: "a", stream_type: "video"}],
            [%{country_code: "us", stream_type: "video"}],
            ["a"],
            [%{"key" => "a", "country_code" => "us"}]
          ] do
        assert {:error, :invalid_keys} = credentials(application, keys: keys)
      end

      # The boundary length itself is accepted.
      assert {:ok, [_]} = credentials(application, keys: [%{valid | key: max_key}])
    end

    test "returns {:error, :invalid_params} for a non-integer participant_id" do
      application = application_fixture()
      _signing_key = signing_key_fixture()
      _de = stream_server_fixture(%{"country" => "de"}) |> assign(application)

      for participant_id <- ["7", 7.0, nil] do
        assert {:error, :invalid_params} =
                 credentials(application, participant_id: participant_id)
      end
    end
  end
end
