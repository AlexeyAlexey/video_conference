defmodule VideoConference.StreamServerAdminPortal.ApplicationsTest do
  use VideoConference.DataCase, async: false

  alias VideoConference.StreamServerAdminPortal.ApiKeySecret
  alias VideoConference.StreamServerAdminPortal.Applications

  alias VideoConference.StreamServerAdminPortal.Applications.{
    ApiKey,
    Application,
    ApplicationDescriptionWasUpdated,
    ApplicationWasAdded,
    ApplicationWasDisabled,
    ApplicationWasEnabled,
    ApplicationWasRenamed
  }

  alias VideoConference.StreamServerAdminPortal.EventStore
  alias VideoConference.StreamServerAdminPortal.Repo, as: PortalRepo
  alias VideoConference.StreamServerAdminPortal.StreamServers

  import VideoConference.StreamServerAdminPortalFixtures

  describe "list_applications/1" do
    test "returns applications ordered by name" do
      app = application_fixture(%{"name" => "zzz app"})

      names = Enum.map(Applications.list_applications(), & &1.name)

      assert "Default App" in names
      assert app.name in names
      assert names == Enum.sort(names)
    end

    test "narrows the list by a case-insensitive name search" do
      _match = application_fixture(%{"name" => "Zucchini App"})
      _other = application_fixture(%{"name" => "plain metrics"})

      names = Enum.map(Applications.list_applications(search: "zucchini"), & &1.name)

      assert names == ["Zucchini App"]
    end

    test "nil and empty search list every application" do
      all = Enum.map(Applications.list_applications(), & &1.id)

      assert Enum.map(Applications.list_applications(search: ""), & &1.id) == all
      assert Enum.map(Applications.list_applications(search: nil), & &1.id) == all
    end
  end

  describe "create_application/1" do
    test "creates an application with a generated UUID and enabled flag" do
      {:ok, %Application{} = application} =
        Applications.create_application(%{"name" => "my app", "description" => "desc"})

      assert {:ok, _} = Ecto.UUID.cast(application.id)
      assert application.name == "my app"
      assert application.description == "desc"
      assert application.enabled == true
      assert application.inserted_at
      assert application.updated_at
    end

    test "returns an error changeset without a name" do
      {:error, changeset} = Applications.create_application(%{"description" => "no name"})

      assert %{name: ["can't be blank"]} = errors_on(changeset)
    end

    test "allows two applications to share a name" do
      application = application_fixture()

      {:ok, %Application{} = other} =
        Applications.create_application(%{"name" => application.name})

      assert other.name == application.name
      assert other.id != application.id
    end

    test "commits the application and an ApplicationWasAdded event together" do
      {:ok, %Application{} = application} =
        Applications.create_application(%{"name" => "my app", "description" => "desc"})

      assert [stored] = EventStore.get_events([inspect(ApplicationWasAdded)], 0)
      assert stored.stream_id == application.id
      assert stored.version == 1

      assert stored.payload == %ApplicationWasAdded{
               stream_id: application.id,
               id: application.id,
               name: "my app",
               description: "desc",
               enabled: true,
               lock_version: 1
             }
    end

    test "a failing create stores no event" do
      {:error, _changeset} = Applications.create_application(%{"description" => "no name"})

      assert EventStore.get_events([inspect(ApplicationWasAdded)], 0) == []
    end
  end

  describe "rename_application/2" do
    test "renames the application" do
      application = application_fixture()

      {:ok, updated} = Applications.rename_application(application.id, "renamed")

      assert updated.name == "renamed"
      assert Applications.get_application!(application.id).name == "renamed"
    end

    test "allows renaming to a name another application already has" do
      application = application_fixture()
      other = application_fixture()

      {:ok, updated} = Applications.rename_application(other.id, application.name)

      assert updated.name == application.name
    end

    test "returns an error changeset without a name" do
      application = application_fixture()

      {:error, changeset} = Applications.rename_application(application.id, "")

      assert %{name: ["can't be blank"]} = errors_on(changeset)
    end

    test "stores an ApplicationWasRenamed event with the incremented lock_version" do
      application = application_fixture()

      {:ok, updated} = Applications.rename_application(application.id, "renamed")
      assert updated.lock_version == 2

      assert [stored] = EventStore.get_events([inspect(ApplicationWasRenamed)], 0)
      assert stored.stream_id == application.id
      assert stored.version == 2

      assert stored.payload == %ApplicationWasRenamed{
               stream_id: application.id,
               id: application.id,
               name: "renamed",
               lock_version: 2
             }
    end

    test "a failing rename stores no event" do
      application = application_fixture()

      {:error, _changeset} = Applications.rename_application(application.id, "")

      assert EventStore.get_events([inspect(ApplicationWasRenamed)], 0) == []
    end
  end

  describe "edit_application_description/2" do
    test "updates the description" do
      application = application_fixture()

      {:ok, updated} =
        Applications.edit_application_description(application.id, "new desc")

      assert updated.description == "new desc"
      assert Applications.get_application!(application.id).description == "new desc"
    end

    test "stores an ApplicationDescriptionWasUpdated event with the incremented lock_version" do
      application = application_fixture()

      {:ok, updated} =
        Applications.edit_application_description(application.id, "new desc")

      assert updated.lock_version == 2

      assert [stored] =
               EventStore.get_events([inspect(ApplicationDescriptionWasUpdated)], 0)

      assert stored.stream_id == application.id
      assert stored.version == 2

      assert stored.payload == %ApplicationDescriptionWasUpdated{
               stream_id: application.id,
               id: application.id,
               description: "new desc",
               lock_version: 2
             }
    end
  end

  describe "enable_application/1 and disable_application/1" do
    test "toggles the enabled flag" do
      application = application_fixture()
      assert application.enabled == true

      {:ok, disabled} = Applications.disable_application(application.id)
      assert disabled.enabled == false
      assert Applications.get_application!(application.id).enabled == false

      {:ok, enabled} = Applications.enable_application(application.id)
      assert enabled.enabled == true
      assert Applications.get_application!(application.id).enabled == true
    end

    test "stores enabled and disabled events with the incremented lock_version" do
      application = application_fixture()

      {:ok, disabled} = Applications.disable_application(application.id)
      assert disabled.lock_version == 2

      {:ok, enabled} = Applications.enable_application(application.id)
      assert enabled.lock_version == 3

      assert [disabled_event] =
               EventStore.get_events([inspect(ApplicationWasDisabled)], 0)

      assert disabled_event.stream_id == application.id

      assert disabled_event.payload == %ApplicationWasDisabled{
               stream_id: application.id,
               id: application.id,
               lock_version: 2
             }

      assert [enabled_event] = EventStore.get_events([inspect(ApplicationWasEnabled)], 0)
      assert enabled_event.stream_id == application.id

      assert enabled_event.payload == %ApplicationWasEnabled{
               stream_id: application.id,
               id: application.id,
               lock_version: 3
             }
    end
  end

  describe "application optimistic locking" do
    test "increments lock_version on each update" do
      application = application_fixture()
      assert application.lock_version == 1

      {:ok, application} = Applications.rename_application(application.id, "renamed")
      assert application.lock_version == 2

      {:ok, application} =
        Applications.edit_application_description(application.id, "desc")

      assert application.lock_version == 3

      {:ok, application} = Applications.disable_application(application.id)
      assert application.lock_version == 4

      assert Applications.get_application!(application.id).lock_version == 4
    end

    test "a stale update returns an error changeset instead of raising" do
      application = application_fixture()
      stale = Applications.get_application!(application.id)

      {:ok, _} = Applications.rename_application(application.id, "renamed")

      assert {:error, changeset} =
               stale
               |> Application.name_changeset(%{"name" => "stale name"})
               |> PortalRepo.update(stale_error_field: :lock_version)

      assert %{lock_version: ["is stale"]} = errors_on(changeset)
      assert Applications.get_application!(application.id).name == "renamed"
    end
  end

  describe "create_api_key/1" do
    test "creates a key under the application and returns the plaintext secret once" do
      application = application_fixture()

      {:ok, %ApiKey{} = api_key} =
        Applications.create_api_key(%{
          "name" => "key one",
          "application_id" => application.id,
          "description" => "desc"
        })

      assert {:ok, _} = Ecto.UUID.cast(api_key.id)
      assert api_key.application_id == application.id
      assert api_key.enabled == true
      assert api_key.lock_version == 1
      assert api_key.prefix =~ ~r/^aak_[0-9a-f-]{36}$/
      assert api_key.plaintext_key =~ ~r/^aak_[0-9a-f-]{36}_[A-Za-z0-9_-]{43}$/
      assert String.starts_with?(api_key.plaintext_key, api_key.prefix <> "_")
      assert ApiKeySecret.verify(api_key.plaintext_key, api_key.hashed_api_key)

      loaded = Applications.get_api_key!(api_key.id)
      assert loaded.prefix == api_key.prefix
      assert loaded.plaintext_key == nil
    end

    test "stores the secret only as a hash" do
      application = application_fixture()

      {:ok, api_key} =
        Applications.create_api_key(%{
          "name" => "key one",
          "application_id" => application.id
        })

      stored = Applications.get_api_key!(api_key.id)

      assert stored.hashed_api_key =~ "$2b$"
      refute stored.hashed_api_key == api_key.plaintext_key
      refute stored.plaintext_key
    end

    test "requires a name and an application_id" do
      {:error, changeset} = Applications.create_api_key(%{})

      assert %{name: ["can't be blank"], application_id: ["can't be blank"]} =
               errors_on(changeset)
    end

    test "rejects a missing application" do
      assert_raise Ecto.ConstraintError, fn ->
        Applications.create_api_key(%{
          "name" => "n",
          "application_id" => Ecto.UUID.generate()
        })
      end
    end

    test "allows duplicate names within the same application" do
      application = application_fixture()
      api_key = api_key_fixture(application)

      {:ok, %ApiKey{} = other_key} =
        Applications.create_api_key(%{
          "name" => api_key.name,
          "application_id" => application.id
        })

      assert other_key.name == api_key.name
      assert other_key.id != api_key.id
    end

    test "allows the same key name on different applications" do
      application = application_fixture()
      other = application_fixture()
      api_key = api_key_fixture(application)

      {:ok, other_key} =
        Applications.create_api_key(%{
          "name" => api_key.name,
          "application_id" => other.id
        })

      assert other_key.application_id == other.id
    end

    test "enforces the prefix unique constraint" do
      application = application_fixture()
      existing = api_key_fixture(application)

      {:error, changeset} =
        %ApiKey{}
        |> ApiKey.changeset(%{
          "name" => "other",
          "application_id" => application.id
        })
        |> Ecto.Changeset.put_change(:prefix, existing.prefix)
        |> Ecto.Changeset.put_change(:hashed_api_key, "another-hash")
        |> PortalRepo.insert()

      assert %{prefix: ["has already been taken"]} = errors_on(changeset)
    end

    test "enforces the hashed secret unique constraint per application" do
      application = application_fixture()
      existing = api_key_fixture(application)

      {:error, changeset} =
        %ApiKey{}
        |> ApiKey.changeset(%{
          "name" => "other",
          "application_id" => application.id
        })
        |> Ecto.Changeset.put_change(:prefix, "aak_" <> Ecto.UUID.generate())
        |> Ecto.Changeset.put_change(:hashed_api_key, existing.hashed_api_key)
        |> PortalRepo.insert()

      assert %{hashed_api_key: ["has already been taken"]} = errors_on(changeset)
    end
  end

  describe "list_api_keys/1" do
    test "returns the application's keys ordered by name" do
      application = application_fixture()
      b_key = api_key_fixture(application, %{"name" => "b-key"})
      a_key = api_key_fixture(application, %{"name" => "a-key"})
      _other = api_key_fixture(application_fixture())

      keys = Applications.list_api_keys(application.id)

      assert Enum.map(keys, & &1.id) == [a_key.id, b_key.id]
    end
  end

  describe "get_api_key!/1" do
    test "returns the key and raises when missing" do
      key = api_key_fixture(application_fixture())

      assert Applications.get_api_key!(key.id).id == key.id

      assert_raise Ecto.NoResultsError, fn ->
        Applications.get_api_key!(Ecto.UUID.generate())
      end
    end
  end

  describe "get_api_key_by_prefix/1" do
    test "returns the key carrying the prefix" do
      key = api_key_fixture(application_fixture())

      assert {:ok, %ApiKey{} = found} = Applications.get_api_key_by_prefix(key.prefix)
      assert found.id == key.id
    end

    test "returns {:error, :not_found} when no key carries the prefix" do
      assert Applications.get_api_key_by_prefix("aak_" <> Ecto.UUID.generate()) ==
               {:error, :not_found}
    end

    test "returns a disabled key" do
      key = api_key_fixture(application_fixture())
      {:ok, key} = Applications.disable_api_key(key.id)

      assert {:ok, %ApiKey{enabled: false}} = Applications.get_api_key_by_prefix(key.prefix)
    end
  end

  describe "get_api_key_by_prefix/2" do
    test ":application_enabled returns the key of an enabled application" do
      key = api_key_fixture(application_fixture())

      assert {:ok, %ApiKey{} = found} =
               Applications.get_api_key_by_prefix(key.prefix, :application_enabled)

      assert found.id == key.id
    end

    test ":application_enabled returns {:error, :not_found} for a disabled application" do
      application = application_fixture()
      key = api_key_fixture(application)
      {:ok, _application} = Applications.disable_application(application.id)

      assert Applications.get_api_key_by_prefix(key.prefix, :application_enabled) ==
               {:error, :not_found}
    end

    test "without the filter a disabled application's key is still returned" do
      application = application_fixture()
      key = api_key_fixture(application)
      {:ok, _application} = Applications.disable_application(application.id)

      assert {:ok, %ApiKey{} = found} = Applications.get_api_key_by_prefix(key.prefix)
      assert found.id == key.id
    end
  end

  describe "api key field updates" do
    test "rename, description edit, and enable/disable bump lock_version" do
      key = api_key_fixture(application_fixture())
      assert key.lock_version == 1

      {:ok, key} = Applications.rename_api_key(key.id, "renamed")
      assert key.name == "renamed"
      assert key.lock_version == 2

      {:ok, key} = Applications.edit_api_key_description(key.id, "new desc")
      assert key.description == "new desc"
      assert key.lock_version == 3

      {:ok, key} = Applications.disable_api_key(key.id)
      assert key.enabled == false
      assert key.lock_version == 4

      {:ok, key} = Applications.enable_api_key(key.id)
      assert key.enabled == true
      assert key.lock_version == 5

      assert Applications.get_api_key!(key.id).lock_version == 5
    end

    test "rename requires a name" do
      key = api_key_fixture(application_fixture())

      {:error, changeset} = Applications.rename_api_key(key.id, "")

      assert %{name: ["can't be blank"]} = errors_on(changeset)
    end

    test "a stale update returns an error changeset instead of raising" do
      key = api_key_fixture(application_fixture())
      stale = Applications.get_api_key!(key.id)

      {:ok, _} = Applications.rename_api_key(key.id, "renamed")

      assert {:error, changeset} =
               stale
               |> ApiKey.name_changeset(%{"name" => "stale name"})
               |> PortalRepo.update(stale_error_field: :lock_version)

      assert %{lock_version: ["is stale"]} = errors_on(changeset)
      assert Applications.get_api_key!(key.id).name == "renamed"
    end

    test "no update path can change the hashed secret" do
      key = api_key_fixture(application_fixture())
      attrs = %{"hashed_api_key" => "forged"}

      for changeset <- [
            ApiKey.name_changeset(key, Map.put(attrs, "name", "x")),
            ApiKey.description_changeset(key, attrs),
            ApiKey.enabled_changeset(key, Map.put(attrs, "enabled", false))
          ] do
        refute Map.has_key?(changeset.changes, :hashed_api_key)
      end
    end
  end

  describe "change_api_key/2" do
    test "returns a changeset" do
      key = api_key_fixture(application_fixture())

      assert %Ecto.Changeset{} = Applications.change_api_key(key)
    end
  end

  describe "application event new/1" do
    test "ApplicationWasAdded maps all fields from the application" do
      application = %Application{
        id: Ecto.UUID.generate(),
        lock_version: 1,
        name: "name",
        description: "desc",
        enabled: true
      }

      assert ApplicationWasAdded.new(application) == %ApplicationWasAdded{
               stream_id: application.id,
               id: application.id,
               name: "name",
               description: "desc",
               enabled: true,
               lock_version: 1
             }
    end

    test "ApplicationWasRenamed maps all fields from the application" do
      application = %Application{
        id: Ecto.UUID.generate(),
        lock_version: 2,
        name: "renamed",
        description: "desc",
        enabled: false
      }

      assert ApplicationWasRenamed.new(application) == %ApplicationWasRenamed{
               stream_id: application.id,
               id: application.id,
               name: "renamed",
               lock_version: 2
             }
    end

    test "ApplicationDescriptionWasUpdated maps all fields from the application" do
      application = %Application{
        id: Ecto.UUID.generate(),
        lock_version: 3,
        name: "name",
        description: "new desc",
        enabled: true
      }

      assert ApplicationDescriptionWasUpdated.new(application) ==
               %ApplicationDescriptionWasUpdated{
                 stream_id: application.id,
                 id: application.id,
                 description: "new desc",
                 lock_version: 3
               }
    end

    test "ApplicationWasEnabled maps all fields from the application" do
      application = %Application{
        id: Ecto.UUID.generate(),
        lock_version: 4,
        name: "name",
        description: "desc",
        enabled: true
      }

      assert ApplicationWasEnabled.new(application) == %ApplicationWasEnabled{
               stream_id: application.id,
               id: application.id,
               lock_version: 4
             }
    end

    test "ApplicationWasDisabled maps all fields from the application" do
      application = %Application{
        id: Ecto.UUID.generate(),
        lock_version: 5,
        name: "name",
        description: "desc",
        enabled: false
      }

      assert ApplicationWasDisabled.new(application) == %ApplicationWasDisabled{
               stream_id: application.id,
               id: application.id,
               lock_version: 5
             }
    end
  end

  describe "stream_servers/1" do
    test "returns every assigned server grouped by country" do
      application = application_fixture()
      other = application_fixture()
      de_one = stream_server_fixture(%{"name" => "de-one", "country" => "de"})
      de_two = stream_server_fixture(%{"name" => "de-two", "country" => "de"})
      us = stream_server_fixture(%{"country" => "us"})
      no_country = stream_server_fixture(%{"name" => "no-country"})
      _unassigned = stream_server_fixture(%{"country" => "jp"})
      foreign = stream_server_fixture(%{"country" => "fr"})

      {:ok, _} = StreamServers.update_stream_server_load(de_one.id, 10)
      {:ok, _} = StreamServers.update_stream_server_load(de_two.id, 90)

      for {server, app} <- [
            {de_one, application},
            {de_two, application},
            {us, application},
            {no_country, application},
            {foreign, other}
          ] do
        {:ok, _} = StreamServers.assign_application(server.id, app.id)
      end

      pools =
        Applications.stream_servers(
          application_id: application.id,
          country_codes: []
        )

      assert map_size(pools) == 3

      assert Enum.map(pools["de"], & &1.id) |> Enum.sort() ==
               Enum.sort([de_one.id, de_two.id])

      assert Enum.map(pools["us"], & &1.id) == [us.id]
      assert Enum.map(pools[nil], & &1.id) == [no_country.id]
    end

    test "filters by the country_codes list" do
      application = application_fixture()
      de = stream_server_fixture(%{"country" => "de"})
      us = stream_server_fixture(%{"country" => "us"})
      jp = stream_server_fixture(%{"country" => "jp"})
      no_country = stream_server_fixture()

      for server <- [de, us, jp, no_country] do
        {:ok, _} = StreamServers.assign_application(server.id, application.id)
      end

      pools =
        Applications.stream_servers(
          application_id: application.id,
          country_codes: ["de", "us"]
        )

      assert map_size(pools) == 2
      assert Enum.map(pools["de"], & &1.id) == [de.id]
      assert Enum.map(pools["us"], & &1.id) == [us.id]
    end

    test "returns %{} when the application has no assigned servers" do
      application = application_fixture()
      other = application_fixture()
      {:ok, _} = StreamServers.assign_application(stream_server_fixture().id, other.id)

      assert Applications.stream_servers(
               application_id: application.id,
               country_codes: []
             ) == %{}
    end
  end

  describe "available_countries/1" do
    test "returns the sorted unique countries of assigned servers" do
      application = application_fixture()
      other = application_fixture()

      for {attrs, app} <- [
            {%{"country" => "us"}, application},
            {%{"country" => "de"}, application},
            {%{"country" => "gb"}, application},
            {%{"country" => "de"}, application},
            {%{"name" => "no-country"}, application},
            {%{"country" => "fr"}, other}
          ] do
        server = stream_server_fixture(attrs)
        {:ok, _} = StreamServers.assign_application(server.id, app.id)
      end

      assert Applications.available_countries(application_id: application.id) ==
               ["de", "gb", "us"]
    end

    test "returns countries regardless of server load" do
      application = application_fixture()
      server = stream_server_fixture(%{"country" => "de"})
      {:ok, _} = StreamServers.update_stream_server_load(server.id, 90)
      {:ok, _} = StreamServers.assign_application(server.id, application.id)

      assert Applications.available_countries(application_id: application.id) == ["de"]
    end

    test "returns [] when no assigned server has a country" do
      application = application_fixture()
      no_country = stream_server_fixture(%{"name" => "no-country"})
      {:ok, _} = StreamServers.assign_application(no_country.id, application.id)

      assert Applications.available_countries(application_id: application.id) == []
    end
  end

  describe "authenticated_application/1" do
    test "returns {:ok, application} for an application credential" do
      application = application_fixture()
      {api_key, _secret} = api_key_with_secret_fixture(application)

      assert {:ok, %Application{} = resolved} =
               Applications.authenticated_application({:application, api_key})

      assert resolved.id == application.id
    end

    test "returns {:error, :not_found} for a disabled application" do
      application = application_fixture()
      {api_key, _secret} = api_key_with_secret_fixture(application)
      {:ok, _} = Applications.disable_application(application.id)

      assert Applications.authenticated_application({:application, api_key}) ==
               {:error, :not_found}
    end

    test "returns {:error, :unauthorized} for a non-application credential" do
      stream_server_key = stream_server_api_key_fixture(stream_server_fixture())

      assert Applications.authenticated_application({:stream_server, stream_server_key}) ==
               {:error, :unauthorized}

      assert Applications.authenticated_application(nil) == {:error, :unauthorized}
    end
  end
end
