defmodule VideoConference.StreamServerAdminPortal.Applications.ConnectionInfoTest do
  use VideoConference.DataCase, async: false

  alias VideoConference.StreamServerAdminPortal.Applications
  alias VideoConference.StreamServerAdminPortal.StreamServers

  import VideoConference.StreamServerAdminPortalFixtures

  defp assign(server, application) do
    {:ok, _} = StreamServers.assign_application(server.id, application.id)
    server
  end

  defp connection_info(application, keys) do
    Applications.connection_info(application_id: application.id, keys: keys)
  end

  describe "connection_info/1" do
    test "returns an entry per requested key in request order" do
      application = application_fixture()

      de =
        %{"country" => "de", "cert_hash" => "abc"}
        |> stream_server_fixture()
        |> assign(application)

      us =
        %{"country" => "us"}
        |> stream_server_fixture()
        |> assign(application)

      assert {:ok, info} =
               connection_info(application, [
                 %{key: "room-a", country_code: "de"},
                 %{key: "room-b", country_code: "us"}
               ])

      assert info == [
               %{
                 key: "room-a",
                 country_code: "de",
                 url: "https://" <> de.host,
                 cert_hash: "abc"
               },
               %{key: "room-b", country_code: "us", url: "https://" <> us.host}
             ]
    end

    test "normalizes codes case-insensitively" do
      application = application_fixture()
      de = %{"country" => "de"} |> stream_server_fixture() |> assign(application)

      assert {:ok, info} =
               connection_info(application, [
                 %{key: "upper", country_code: "DE"},
                 %{key: "mixed", country_code: "De"}
               ])

      assert info == [
               %{key: "upper", country_code: "de", url: "https://" <> de.host},
               %{key: "mixed", country_code: "de", url: "https://" <> de.host}
             ]
    end

    test "omits cert_hash when the selected server has none" do
      application = application_fixture()
      de = %{"country" => "de"} |> stream_server_fixture() |> assign(application)

      assert {:ok, [info]} =
               connection_info(application, [%{key: "room", country_code: "de"}])

      assert info == %{key: "room", country_code: "de", url: "https://" <> de.host}
    end

    test "the same key and country always resolves to the same server" do
      application = application_fixture()

      for _ <- 1..3,
          do: stream_server_fixture(%{"country" => "de"}) |> assign(application)

      keys = [%{key: "pinned", country_code: "de"}]

      assert {:ok, [first]} = connection_info(application, keys)

      for _ <- 1..5 do
        assert {:ok, [^first]} = connection_info(application, keys)
      end
    end

    test "the same key resolves from each country's own pool" do
      application = application_fixture()
      de = %{"country" => "de"} |> stream_server_fixture() |> assign(application)
      us = %{"country" => "us"} |> stream_server_fixture() |> assign(application)

      assert {:ok, info} =
               connection_info(application, [
                 %{key: "room", country_code: "de"},
                 %{key: "room", country_code: "us"}
               ])

      assert info == [
               %{key: "room", country_code: "de", url: "https://" <> de.host},
               %{key: "room", country_code: "us", url: "https://" <> us.host}
             ]
    end

    test "different keys can resolve to different servers" do
      application = application_fixture()

      servers =
        for _ <- 1..5,
            do: stream_server_fixture(%{"country" => "de"}) |> assign(application)

      urls = Enum.map(servers, &("https://" <> &1.host))

      keys = for i <- 1..20, do: %{key: "key-#{i}", country_code: "de"}

      assert {:ok, info} = connection_info(application, keys)

      resolved = Enum.map(info, & &1.url)

      assert length(Enum.uniq(resolved)) > 1
      assert Enum.all?(resolved, &(&1 in urls))
    end

    test "a pool change remaps only the keys that hashed to the departed server" do
      application = application_fixture()

      [departed | _rest] =
        servers =
        for _ <- 1..4,
            do: stream_server_fixture(%{"country" => "de"}) |> assign(application)

      keys = for i <- 1..12, do: %{key: "key-#{i}", country_code: "de"}

      assert {:ok, before} = connection_info(application, keys)

      {:ok, _} = StreamServers.unassign_application(departed.id, application.id)

      assert {:ok, after_removal} = connection_info(application, keys)

      departed_url = "https://" <> departed.host

      affected =
        Enum.zip(before, after_removal)
        |> Enum.filter(fn {old, _new} -> old.url == departed_url end)

      unaffected =
        Enum.zip(before, after_removal)
        |> Enum.filter(fn {old, _new} -> old.url != departed_url end)

      assert affected != []
      assert Enum.all?(unaffected, fn {old, new} -> old == new end)

      # Every affected key deterministically moved to a server drawn
      # from the remaining pool.
      replacement_urls = after_removal |> Enum.map(& &1.url) |> Enum.uniq()
      remaining_urls = Enum.map(servers -- [departed], &("https://" <> &1.host))

      assert replacement_urls -- remaining_urls == []

      assert {:ok, ^after_removal} = connection_info(application, keys)
    end

    test "server load does not affect selection" do
      application = application_fixture()

      busy = %{"country" => "de"} |> stream_server_fixture() |> assign(application)
      idle = %{"country" => "de"} |> stream_server_fixture() |> assign(application)

      {:ok, _} = StreamServers.update_stream_server_load(busy.id, 90)
      {:ok, _} = StreamServers.update_stream_server_load(idle.id, 5)

      keys = [%{key: "pinned", country_code: "de"}]

      assert {:ok, [first]} = connection_info(application, keys)

      {:ok, _} = StreamServers.update_stream_server_load(busy.id, 0)
      {:ok, _} = StreamServers.update_stream_server_load(idle.id, 100)

      assert {:ok, [^first]} = connection_info(application, keys)
    end

    test "\"any\" resolves entries against the whole assigned pool" do
      application = application_fixture()

      servers =
        for attrs <- [%{"country" => "de"}, %{"country" => "us"}, %{}],
            do: stream_server_fixture(attrs) |> assign(application)

      urls = Enum.map(servers, &("https://" <> &1.host))

      keys = for i <- 1..30, do: %{key: "key-#{i}", country_code: "any"}

      assert {:ok, info} = connection_info(application, keys)

      assert Enum.all?(info, &(&1.country_code == "any"))
      assert info |> Enum.map(& &1.url) |> Enum.uniq() |> Enum.sort() == Enum.sort(urls)
    end

    test "\"any\" resolves to a server without a country" do
      application = application_fixture()
      server = stream_server_fixture() |> assign(application)

      assert {:ok, [info]} =
               connection_info(application, [%{key: "a", country_code: "any"}])

      assert info == %{key: "a", country_code: "any", url: "https://" <> server.host}
    end

    test "\"any\" is matched case-insensitively" do
      application = application_fixture()
      de = %{"country" => "de"} |> stream_server_fixture() |> assign(application)

      assert {:ok, info} =
               connection_info(application, [
                 %{key: "upper", country_code: "ANY"},
                 %{key: "mixed", country_code: "Any"}
               ])

      assert info == [
               %{key: "upper", country_code: "any", url: "https://" <> de.host},
               %{key: "mixed", country_code: "any", url: "https://" <> de.host}
             ]
    end

    test "\"any\" is unsatisfiable when nothing is assigned" do
      application = application_fixture()

      assert {:error, :unprocessable_entity, ["any"]} =
               connection_info(application, [%{key: "a", country_code: "any"}])
    end

    test "returns {:error, :unprocessable_entity, codes} for unsatisfiable countries" do
      application = application_fixture()
      _us = %{"country" => "us"} |> stream_server_fixture() |> assign(application)

      assert {:error, :unprocessable_entity, ["de", "fr"]} =
               connection_info(application, [
                 %{key: "a", country_code: "us"},
                 %{key: "b", country_code: "de"},
                 %{key: "c", country_code: "de"},
                 %{key: "d", country_code: "fr"}
               ])
    end

    test "returns {:error, :unprocessable_entity, codes} when nothing is assigned" do
      application = application_fixture()

      assert {:error, :unprocessable_entity, ["de"]} =
               connection_info(application, [%{key: "a", country_code: "de"}])
    end

    test "returns {:ok, []} for an empty keys list" do
      application = application_fixture()

      assert {:ok, []} = connection_info(application, [])
    end

    test "returns {:error, :invalid_keys} for a malformed entry" do
      application = application_fixture()
      us = %{"country" => "us"} |> stream_server_fixture() |> assign(application)

      valid = %{key: "a", country_code: "us"}

      assert {:error, :invalid_keys} = connection_info(application, [%{valid | key: ""}])
      assert {:error, :invalid_keys} = connection_info(application, [%{valid | key: 1}])

      assert {:error, :invalid_keys} =
               connection_info(application, [%{valid | country_code: "usa"}])

      assert {:error, :invalid_keys} =
               connection_info(application, [%{valid | country_code: "u1"}])

      assert {:error, :invalid_keys} = connection_info(application, [%{key: "a"}])
      assert {:error, :invalid_keys} = connection_info(application, [%{country_code: "us"}])
      assert {:error, :invalid_keys} = connection_info(application, ["a"])

      assert {:ok, [%{url: "https://" <> us_host}]} =
               connection_info(application, [valid])

      assert us_host == us.host
    end
  end
end
