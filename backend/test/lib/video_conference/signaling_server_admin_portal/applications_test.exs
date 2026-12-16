defmodule VideoConference.SignalingServerAdminPortal.ApplicationsTest do
  use VideoConference.DataCase, async: false

  alias VideoConference.SignalingServerAdminPortal.ApiKeySecret
  alias VideoConference.SignalingServerAdminPortal.Applications

  alias VideoConference.SignalingServerAdminPortal.Applications.{
    ApiKey,
    Application,
    ApplicationDescriptionUpdated,
    ApplicationAdded,
    ApplicationDisabled,
    ApplicationEnabled,
    ApplicationRenamed
  }

  alias VideoConference.SignalingServerAdminPortal.EventStore
  alias VideoConference.SignalingServerAdminPortal.Repo, as: PortalRepo
  alias VideoConference.SignalingServerAdminPortal.SignalingServers

  import VideoConference.SignalingServerAdminPortalFixtures

  defp assign_signaling_server(server, application) do
    {:ok, server} = SignalingServers.assign_application(server.id, application.id)
    server
  end

  defp pool_ids(pools) do
    Map.new(pools, fn {country, servers} ->
      {country, Enum.map(servers, & &1.id)}
    end)
  end

  describe "list_applications/1" do
    test "returns applications ordered by name" do
      app = application_fixture(%{"name" => "zzz app"})

      names = Enum.map(Applications.list_applications(), & &1.name)

      assert app.name in names
      assert names == Enum.sort(names)
    end

    test "paginates by :page and :per_page" do
      for name <- ["a", "b", "c", "d", "e"], do: application_fixture(%{"name" => name})

      names = fn opts -> Enum.map(Applications.list_applications(opts), & &1.name) end

      assert names.(page: 1, per_page: 2) == ["a", "b"]
      assert names.(page: 2, per_page: 2) == ["c", "d"]
      assert names.(page: 3, per_page: 2) == ["e"]
      assert names.(page: 4, per_page: 2) == []
      assert names.([]) == ["a", "b", "c", "d", "e"]
    end

    test "filters by :search name text" do
      zucchini = application_fixture(%{"name" => "zucchini"})
      _apple = application_fixture(%{"name" => "apple"})

      assert Enum.map(Applications.list_applications(search: "zucch"), & &1.id) ==
               [zucchini.id]

      all = Applications.list_applications(search: "")

      assert Enum.map(all, & &1.id) ==
               Enum.map(Applications.list_applications(), & &1.id)
    end

    test "count_applications/1 returns the number of applications" do
      assert Applications.count_applications() == 0

      application_fixture()
      application_fixture()

      assert Applications.count_applications() == 2
    end
  end

  describe "create_application/1" do
    test "creates an application with a generated UUID and enabled flag" do
      {:ok, %Application{} = application} =
        Applications.create_application(%{
          "name" => "my app",
          "description" => "desc",
          "channel_name" => "phone_call"
        })

      assert {:ok, _} = Ecto.UUID.cast(application.id)
      assert application.name == "my app"
      assert application.description == "desc"
      assert application.enabled == true
      assert application.channel_name == "phone_call"
      assert application.lock_version == 1
      assert application.inserted_at
      assert application.updated_at
    end

    test "returns an error changeset without a name" do
      {:error, changeset} =
        Applications.create_application(%{
          "description" => "no name",
          "channel_name" => "phone_call"
        })

      assert %{name: ["can't be blank"]} = errors_on(changeset)
    end

    test "returns an error changeset without a channel_name" do
      {:error, changeset} = Applications.create_application(%{"name" => "my app"})

      assert %{channel_name: ["can't be blank"]} = errors_on(changeset)
    end

    test "returns an error changeset for a channel_name outside the fixed list" do
      {:error, changeset} =
        Applications.create_application(%{
          "name" => "my app",
          "channel_name" => "unknown_channel"
        })

      assert %{channel_name: ["is invalid"]} = errors_on(changeset)
    end

    test "channel_names/0 returns the fixed list" do
      assert Application.channel_names() == ~w(shared_link_conference phone_call)
    end

    test "allows two applications to share a name" do
      application = application_fixture()

      {:ok, %Application{} = other} =
        Applications.create_application(%{
          "name" => application.name,
          "channel_name" => "phone_call"
        })

      assert other.name == application.name
      assert other.id != application.id
    end

    test "commits the application and an ApplicationAdded event together" do
      {:ok, %Application{} = application} =
        Applications.create_application(%{
          "name" => "my app",
          "description" => "desc",
          "channel_name" => "phone_call"
        })

      assert [stored] = EventStore.get_events([inspect(ApplicationAdded)], 0)
      assert stored.stream_id == application.id
      assert stored.version == 1

      assert stored.payload == %ApplicationAdded{
               stream_id: application.id,
               id: application.id,
               name: "my app",
               description: "desc",
               enabled: true,
               channel_name: "phone_call",
               lock_version: 1
             }
    end

    test "a failing create stores no event" do
      {:error, _changeset} = Applications.create_application(%{"description" => "no name"})

      assert EventStore.get_events([inspect(ApplicationAdded)], 0) == []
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

    test "stores an ApplicationRenamed event with the incremented lock_version" do
      application = application_fixture()

      {:ok, updated} = Applications.rename_application(application.id, "renamed")
      assert updated.lock_version == 2

      assert [stored] = EventStore.get_events([inspect(ApplicationRenamed)], 0)
      assert stored.stream_id == application.id
      assert stored.version == 2

      assert stored.payload == %ApplicationRenamed{
               stream_id: application.id,
               id: application.id,
               name: "renamed",
               lock_version: 2
             }
    end

    test "a failing rename stores no event" do
      application = application_fixture()

      {:error, _changeset} = Applications.rename_application(application.id, "")

      assert EventStore.get_events([inspect(ApplicationRenamed)], 0) == []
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

    test "stores an ApplicationDescriptionUpdated event with the incremented lock_version" do
      application = application_fixture()

      {:ok, updated} =
        Applications.edit_application_description(application.id, "new desc")

      assert updated.lock_version == 2

      assert [stored] =
               EventStore.get_events([inspect(ApplicationDescriptionUpdated)], 0)

      assert stored.stream_id == application.id
      assert stored.version == 2

      assert stored.payload == %ApplicationDescriptionUpdated{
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
               EventStore.get_events([inspect(ApplicationDisabled)], 0)

      assert disabled_event.stream_id == application.id

      assert disabled_event.payload == %ApplicationDisabled{
               stream_id: application.id,
               id: application.id,
               lock_version: 2
             }

      assert [enabled_event] = EventStore.get_events([inspect(ApplicationEnabled)], 0)
      assert enabled_event.stream_id == application.id

      assert enabled_event.payload == %ApplicationEnabled{
               stream_id: application.id,
               id: application.id,
               lock_version: 3
             }
    end
  end

  describe "application channel_name" do
    test "no update path can change the channel_name" do
      application = application_fixture(%{"channel_name" => "phone_call"})
      attrs = %{"channel_name" => "shared_link_conference"}

      for changeset <- [
            Application.name_changeset(application, Map.put(attrs, "name", "x")),
            Application.description_changeset(application, attrs),
            Application.enabled_changeset(application, Map.put(attrs, "enabled", false))
          ] do
        refute Map.has_key?(changeset.changes, :channel_name)
      end

      {:ok, renamed} = Applications.rename_application(application.id, "renamed")
      assert renamed.channel_name == "phone_call"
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

  describe "change_application/2" do
    test "returns a changeset" do
      application = application_fixture()

      assert %Ecto.Changeset{} = Applications.change_application(application)
    end
  end

  describe "list_api_keys/1" do
    test "returns the application's keys ordered by name" do
      application = application_fixture()
      b_key = application_api_key_fixture(application, %{"name" => "b-key"})
      a_key = application_api_key_fixture(application, %{"name" => "a-key"})
      _other = application_api_key_fixture(application_fixture())

      keys = Applications.list_api_keys(application.id)

      assert Enum.map(keys, & &1.id) == [a_key.id, b_key.id]
    end
  end

  describe "get_api_key!/1" do
    test "returns the key and raises when missing" do
      key = application_api_key_fixture(application_fixture())

      assert Applications.get_api_key!(key.id).id == key.id

      assert_raise Ecto.NoResultsError, fn ->
        Applications.get_api_key!(Ecto.UUID.generate())
      end
    end
  end

  describe "get_api_key_by_prefix/1" do
    test "returns the key carrying the prefix" do
      key = application_api_key_fixture(application_fixture())

      assert {:ok, %ApiKey{} = found} = Applications.get_api_key_by_prefix(key.prefix)
      assert found.id == key.id
    end

    test "returns {:error, :not_found} when no key carries the prefix" do
      assert Applications.get_api_key_by_prefix("saak_" <> Ecto.UUID.generate()) ==
               {:error, :not_found}
    end

    test "returns {:error, :not_found} for a disabled key" do
      key = application_api_key_fixture(application_fixture())
      {:ok, _key} = Applications.disable_api_key(key.id)

      assert Applications.get_api_key_by_prefix(key.prefix) == {:error, :not_found}
    end
  end

  describe "get_api_key_by_prefix/2 with :application_enabled" do
    test "returns the key when its application is enabled" do
      key = application_api_key_fixture(application_fixture())

      assert {:ok, %ApiKey{} = found} =
               Applications.get_api_key_by_prefix(key.prefix, :application_enabled)

      assert found.id == key.id
    end

    test "returns {:error, :not_found} when the key is disabled" do
      key = application_api_key_fixture(application_fixture())
      {:ok, _key} = Applications.disable_api_key(key.id)

      assert Applications.get_api_key_by_prefix(key.prefix, :application_enabled) ==
               {:error, :not_found}
    end

    test "returns {:error, :not_found} when the application is disabled" do
      application = application_fixture()
      key = application_api_key_fixture(application)
      {:ok, _application} = Applications.disable_application(application.id)

      assert Applications.get_api_key_by_prefix(key.prefix, :application_enabled) ==
               {:error, :not_found}
    end

    test "returns {:error, :not_found} when no key carries the prefix" do
      assert Applications.get_api_key_by_prefix(
               "saak_" <> Ecto.UUID.generate(),
               :application_enabled
             ) == {:error, :not_found}
    end
  end

  describe "authenticated_application/1" do
    test "resolves an {:application, key} credential to the enabled application" do
      application = application_fixture()
      key = application_api_key_fixture(application)

      assert {:ok, %Application{} = resolved} =
               Applications.authenticated_application({:application, key})

      assert resolved.id == application.id
    end

    test "returns {:error, :not_found} when the application is disabled" do
      application = application_fixture()
      key = application_api_key_fixture(application)
      {:ok, _application} = Applications.disable_application(application.id)

      assert Applications.authenticated_application({:application, key}) ==
               {:error, :not_found}
    end

    test "returns {:error, :not_found} when the application is missing" do
      application = application_fixture()
      key = application_api_key_fixture(application)

      assert Applications.authenticated_application(
               {:application, %{key | application_id: Ecto.UUID.generate()}}
             ) == {:error, :not_found}
    end

    test "returns {:error, :unauthorized} for other credential shapes" do
      assert Applications.authenticated_application({:signaling_server, %{}}) ==
               {:error, :unauthorized}

      assert Applications.authenticated_application(nil) == {:error, :unauthorized}
    end
  end

  describe "signaling_servers/1" do
    test "groups assigned servers by country" do
      application = application_fixture()

      de =
        signaling_server_fixture(%{"country" => "de"})
        |> assign_signaling_server(application)

      us =
        signaling_server_fixture(%{"country" => "us"})
        |> assign_signaling_server(application)

      no_country = signaling_server_fixture() |> assign_signaling_server(application)

      # A server assigned to a different application does not participate.
      _other = signaling_server_fixture(%{"country" => "de"})

      pools =
        Applications.signaling_servers(
          application_id: application.id,
          country_codes: []
        )

      assert pool_ids(pools) == %{
               "de" => [de.id],
               "us" => [us.id],
               nil => [no_country.id]
             }
    end

    test "filters pools by country_codes" do
      application = application_fixture()

      de =
        signaling_server_fixture(%{"country" => "de"})
        |> assign_signaling_server(application)

      _us =
        signaling_server_fixture(%{"country" => "us"})
        |> assign_signaling_server(application)

      _no_country = signaling_server_fixture() |> assign_signaling_server(application)

      pools =
        Applications.signaling_servers(
          application_id: application.id,
          country_codes: ["de"]
        )

      assert pool_ids(pools) == %{"de" => [de.id]}
    end

    test "nil country_codes returns every assigned server" do
      application = application_fixture()

      de =
        signaling_server_fixture(%{"country" => "de"})
        |> assign_signaling_server(application)

      no_country = signaling_server_fixture() |> assign_signaling_server(application)

      pools =
        Applications.signaling_servers(
          application_id: application.id,
          country_codes: nil
        )

      assert pool_ids(pools) == %{"de" => [de.id], nil => [no_country.id]}
    end

    test "returns an empty map when nothing is assigned" do
      application = application_fixture()

      assert Applications.signaling_servers(
               application_id: application.id,
               country_codes: []
             ) == %{}
    end
  end

  describe "create_api_key/1" do
    test "creates a key with defaults and returns the plaintext secret once" do
      application = application_fixture()

      {:ok, %ApiKey{} = api_key} =
        Applications.create_api_key(%{
          "name" => "customer-backend",
          "application_id" => application.id
        })

      assert {:ok, _} = Ecto.UUID.cast(api_key.id)
      assert api_key.name == "customer-backend"
      assert api_key.application_id == application.id
      assert api_key.enabled == true
      assert api_key.lock_version == 1
      assert api_key.prefix =~ ~r/^saak_[0-9a-f-]{36}$/
      assert api_key.plaintext_key =~ ~r/^saak_/
      assert String.starts_with?(api_key.plaintext_key, api_key.prefix <> "_")
      assert api_key.hashed_api_key != api_key.plaintext_key

      loaded = Applications.get_api_key!(api_key.id)
      assert loaded.plaintext_key == nil
      assert loaded.hashed_api_key == api_key.hashed_api_key
    end

    test "persists only the bcrypt hash of the secret" do
      application = application_fixture()

      {:ok, api_key} =
        Applications.create_api_key(%{"name" => "n", "application_id" => application.id})

      assert ApiKeySecret.verify(api_key.plaintext_key, api_key.hashed_api_key)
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

    test "allows two keys on the same application to share a name" do
      application = application_fixture()
      first = application_api_key_fixture(application, %{"name" => "customer-backend"})

      {:ok, %ApiKey{} = second} =
        Applications.create_api_key(%{
          "name" => "customer-backend",
          "application_id" => application.id
        })

      assert second.name == first.name
      assert second.id != first.id
    end

    test "enforces the prefix unique constraint" do
      application = application_fixture()
      existing = application_api_key_fixture(application)

      {:error, changeset} =
        %ApiKey{}
        |> ApiKey.changeset(%{"name" => "other", "application_id" => application.id})
        |> Ecto.Changeset.put_change(:prefix, existing.prefix)
        |> Ecto.Changeset.put_change(:hashed_api_key, "another-hash")
        |> PortalRepo.insert()

      assert %{prefix: ["has already been taken"]} = errors_on(changeset)
    end

    test "enforces the hashed secret unique constraint per application" do
      application = application_fixture()
      existing = application_api_key_fixture(application)

      {:error, changeset} =
        %ApiKey{}
        |> ApiKey.changeset(%{"name" => "other", "application_id" => application.id})
        |> Ecto.Changeset.put_change(:prefix, "saak_" <> Ecto.UUID.generate())
        |> Ecto.Changeset.put_change(:hashed_api_key, existing.hashed_api_key)
        |> PortalRepo.insert()

      assert %{hashed_api_key: ["has already been taken"]} = errors_on(changeset)
    end
  end

  describe "application api key field updates" do
    test "rename, description edit, and enable/disable bump lock_version" do
      key = application_api_key_fixture(application_fixture())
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
      key = application_api_key_fixture(application_fixture())

      {:error, changeset} = Applications.rename_api_key(key.id, "")

      assert %{name: ["can't be blank"]} = errors_on(changeset)
    end

    test "a stale update returns an error changeset instead of raising" do
      key = application_api_key_fixture(application_fixture())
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
      key = application_api_key_fixture(application_fixture())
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
      key = application_api_key_fixture(application_fixture())
      assert %Ecto.Changeset{} = Applications.change_api_key(key)
    end
  end
end
