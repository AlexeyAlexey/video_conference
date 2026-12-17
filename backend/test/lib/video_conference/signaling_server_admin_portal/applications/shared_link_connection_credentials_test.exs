defmodule VideoConference.SignalingServerAdminPortal.Applications.SharedLinkConnectionCredentialsTest do
  use VideoConference.DataCase, async: false

  import VideoConference.SignalingServerAdminPortalFixtures

  alias VideoConference.SignalingServerAdminPortal.Applications
  alias VideoConference.SignalingServerAdminPortal.AuthToken
  alias VideoConference.SignalingServerAdminPortal.SignalingServers
  alias VideoConference.SignalingServerAdminPortal.SigningKeys

  defp assign(server, application) do
    {:ok, _} = SignalingServers.assign_application(server.id, application.id)
    server
  end

  defp credentials(application, overrides \\ []) do
    opts =
      Keyword.merge(
        [
          application_id: application.id,
          country_code: "de",
          shared_link_id: "link123",
          participant_id: 7,
          exp: Joken.current_time() + 3600
        ],
        overrides
      )

    Applications.shared_link_connection_credentials(
      application_id: opts[:application_id],
      country_code: opts[:country_code],
      shared_link_id: opts[:shared_link_id],
      participant_id: opts[:participant_id],
      exp: opts[:exp]
    )
  end

  defp stub_socket_scheme(scheme) do
    previous = Application.get_env(:video_conference, :signaling_server_admin_portal)

    Application.put_env(
      :video_conference,
      :signaling_server_admin_portal,
      Keyword.put(previous || [], :socket_scheme, scheme)
    )

    on_exit(fn ->
      if is_nil(previous) do
        Application.delete_env(:video_conference, :signaling_server_admin_portal)
      else
        Application.put_env(:video_conference, :signaling_server_admin_portal, previous)
      end
    end)
  end

  describe "shared_link_connection_credentials/1" do
    test "returns the socket uri, topic, join token and normalized country code" do
      application = application_fixture()
      signing_key = signing_key_fixture()
      server = signaling_server_fixture(%{"country" => "de"}) |> assign(application)
      exp = Joken.current_time() + 3600

      assert {:ok, credentials} =
               credentials(application,
                 country_code: "DE",
                 shared_link_id: "link123",
                 participant_id: 7,
                 exp: exp
               )

      assert credentials.uri == "wss://" <> server.host <> "/socket"

      assert credentials.topic ==
               "shared_link_conference:" <> application.id <> "/link123"

      assert credentials.country_code == "de"

      assert {:ok, header} = Joken.peek_header(credentials.token)
      assert header["kid"] == signing_key.id
      assert header["alg"] == signing_key.algorithm

      assert {:ok, claims} = AuthToken.verify_token(credentials.token, signing_key)
      assert claims["topic_prefix"] == "shared_link_conference"
      assert claims["topic_postfix"] == application.id <> "/link123"
      assert claims["shared_link_id"] == "link123"
      assert claims["participant_id"] == 7
      assert claims["application_id"] == application.id
      assert claims["host"] == server.host
      assert claims["exp"] == exp
    end

    test "the same shared link always resolves to the same server" do
      application = application_fixture()
      _signing_key = signing_key_fixture()

      for _ <- 1..3,
          do: signaling_server_fixture(%{"country" => "de"}) |> assign(application)

      assert {:ok, first} = credentials(application)

      for _ <- 1..5 do
        # The join token differs per call (jti); the resolution is stable.
        assert {:ok, same} = credentials(application)
        assert same.uri == first.uri
        assert same.topic == first.topic
        assert same.country_code == first.country_code
      end
    end

    test "different participants of a shared link land on the same server" do
      application = application_fixture()
      _signing_key = signing_key_fixture()

      for _ <- 1..3,
          do: signaling_server_fixture(%{"country" => "de"}) |> assign(application)

      assert {:ok, %{uri: uri}} = credentials(application, participant_id: 1)
      assert {:ok, %{uri: ^uri}} = credentials(application, participant_id: 2)
    end

    test "\"any\" resolves against the whole assigned pool" do
      application = application_fixture()
      _signing_key = signing_key_fixture()

      servers =
        for attrs <- [%{"country" => "de"}, %{"country" => "us"}, %{}],
            do: signaling_server_fixture(attrs) |> assign(application)

      uris = Enum.map(servers, &("wss://" <> &1.host <> "/socket"))

      assert {:ok, credentials} = credentials(application, country_code: "any")
      assert credentials.country_code == "any"
      assert credentials.uri in uris

      # Different shared links can land on different servers of the pool.
      other_uris =
        for i <- 1..30 do
          {:ok, %{uri: uri}} =
            credentials(application,
              country_code: "any",
              shared_link_id: "link-#{i}"
            )

          uri
        end

      assert Enum.all?(other_uris, &(&1 in uris))
      assert length(Enum.uniq(other_uris)) > 1
    end

    test "\"any\" resolves to a server without a country" do
      application = application_fixture()
      _signing_key = signing_key_fixture()
      server = signaling_server_fixture() |> assign(application)

      assert {:ok, credentials} = credentials(application, country_code: "ANY")

      assert credentials.country_code == "any"
      assert credentials.uri == "wss://" <> server.host <> "/socket"
    end

    test "the uri scheme comes from the configured socket scheme" do
      stub_socket_scheme("ws")

      application = application_fixture()
      _signing_key = signing_key_fixture()
      server = signaling_server_fixture(%{"country" => "de"}) |> assign(application)

      assert {:ok, credentials} = credentials(application)
      assert credentials.uri == "ws://" <> server.host <> "/socket"
    end

    test "an unrecognized configured scheme falls back to wss" do
      stub_socket_scheme("http")

      application = application_fixture()
      _signing_key = signing_key_fixture()
      server = signaling_server_fixture(%{"country" => "de"}) |> assign(application)

      assert {:ok, credentials} = credentials(application)
      assert credentials.uri == "wss://" <> server.host <> "/socket"
    end

    test "returns {:error, :unprocessable_entity, code} for an unsatisfiable country" do
      application = application_fixture()
      _signing_key = signing_key_fixture()
      _us = signaling_server_fixture(%{"country" => "us"}) |> assign(application)

      assert {:error, :unprocessable_entity, "de"} = credentials(application)
    end

    test "\"any\" is unsatisfiable when nothing is assigned" do
      application = application_fixture()
      _signing_key = signing_key_fixture()

      assert {:error, :unprocessable_entity, "any"} =
               credentials(application, country_code: "any")
    end

    test "returns {:error, :service_unavailable} when there is no usable signing key" do
      application = application_fixture()
      _de = signaling_server_fixture(%{"country" => "de"}) |> assign(application)

      assert {:error, :service_unavailable} = credentials(application)
    end

    test "a disabled or deleted signing key is not usable" do
      application = application_fixture()
      _de = signaling_server_fixture(%{"country" => "de"}) |> assign(application)

      key = signing_key_fixture()
      {:ok, _} = SigningKeys.disable_signing_key(key)

      assert {:error, :service_unavailable} = credentials(application)

      {:ok, _} = SigningKeys.delete_signing_key(signing_key_fixture())

      assert {:error, :service_unavailable} = credentials(application)
    end

    test "returns {:error, :not_found} when the application is disabled" do
      application = application_fixture()
      _signing_key = signing_key_fixture()
      _de = signaling_server_fixture(%{"country" => "de"}) |> assign(application)

      {:ok, _} = Applications.disable_application(application.id)

      assert {:error, :not_found} = credentials(application)
    end

    test "returns {:error, :not_found} when the application is missing" do
      application = application_fixture()
      _signing_key = signing_key_fixture()

      assert {:error, :not_found} =
               credentials(application, application_id: Ecto.UUID.generate())
    end

    test "returns {:error, :invalid_params} for a malformed request" do
      application = application_fixture()
      _signing_key = signing_key_fixture()
      _de = signaling_server_fixture(%{"country" => "de"}) |> assign(application)

      for overrides <- [
            [country_code: "usa"],
            [country_code: "d1"],
            [country_code: "aa"],
            [country_code: nil],
            [country_code: 1],
            [shared_link_id: ""],
            [shared_link_id: String.duplicate("a", 65)],
            [shared_link_id: nil],
            [participant_id: "7"],
            [participant_id: nil]
          ] do
        assert {:error, :invalid_params} = credentials(application, overrides)
      end
    end
  end
end
