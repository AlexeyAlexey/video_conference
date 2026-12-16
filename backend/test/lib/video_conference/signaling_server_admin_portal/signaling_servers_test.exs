defmodule VideoConference.SignalingServerAdminPortal.SignalingServersTest do
  use VideoConference.DataCase, async: false

  import VideoConference.SignalingServerAdminPortalFixtures

  alias VideoConference.SignalingServerAdminPortal.ApiKeySecret
  alias VideoConference.SignalingServerAdminPortal.EventStore
  alias VideoConference.SignalingServerAdminPortal.Repo, as: PortalRepo
  alias VideoConference.SignalingServerAdminPortal.SignalingServers

  alias VideoConference.SignalingServerAdminPortal.SignalingServers.{
    ApiKey,
    SignalingServer,
    SignalingServerAdded,
    SignalingServerAssignedToApplication,
    SignalingServerCountryUpdated,
    SignalingServerDescriptionUpdated,
    SignalingServerRenamed,
    SignalingServerUnassignedFromApplication
  }

  describe "list_signaling_servers/1" do
    test "returns all signaling servers ordered by name with applications preloaded" do
      application = application_fixture()
      b_server = signaling_server_fixture(%{"name" => "b-server"})
      a_server = signaling_server_fixture(%{"name" => "a-server"})
      {:ok, _} = SignalingServers.assign_application(b_server.id, application.id)

      servers = SignalingServers.list_signaling_servers()

      assert Enum.map(servers, & &1.id) == [a_server.id, b_server.id]

      b_server = Enum.find(servers, &(&1.id == b_server.id))
      assert [loaded] = b_server.applications
      assert loaded.id == application.id
    end

    test "filters by application_id" do
      application = application_fixture()
      other = application_fixture()
      assigned = signaling_server_fixture(%{"name" => "assigned"})
      _unassigned = signaling_server_fixture(%{"name" => "unassigned"})
      {:ok, _} = SignalingServers.assign_application(assigned.id, application.id)

      servers = SignalingServers.list_signaling_servers(application_id: application.id)

      assert Enum.map(servers, & &1.id) == [assigned.id]

      assert SignalingServers.list_signaling_servers(application_id: other.id) == []
    end

    test "filters to unassigned servers" do
      application = application_fixture()
      assigned = signaling_server_fixture(%{"name" => "assigned"})
      unassigned = signaling_server_fixture(%{"name" => "unassigned"})
      {:ok, _} = SignalingServers.assign_application(assigned.id, application.id)

      servers = SignalingServers.list_signaling_servers(application_id: "unassigned")

      assert Enum.map(servers, & &1.id) == [unassigned.id]
    end

    test "filters by name or host search text" do
      zucchini = signaling_server_fixture(%{"name" => "zucchini", "host" => "z.example.test"})
      by_host = signaling_server_fixture(%{"name" => "other", "host" => "zucch.example.test"})
      _apple = signaling_server_fixture(%{"name" => "apple", "host" => "a.example.test"})

      by_name = SignalingServers.list_signaling_servers(search: "zucchin")
      assert Enum.map(by_name, & &1.id) == [zucchini.id]

      by_host_result = SignalingServers.list_signaling_servers(search: "zucch.example")
      assert Enum.map(by_host_result, & &1.id) == [by_host.id]

      assert SignalingServers.list_signaling_servers(search: "zucch") |> Enum.map(& &1.id) ==
               [by_host.id, zucchini.id]

      all = SignalingServers.list_signaling_servers(search: "")

      assert Enum.map(all, & &1.id) ==
               Enum.map(SignalingServers.list_signaling_servers(), & &1.id)
    end

    test "count_signaling_servers/1 returns the number of matching servers" do
      assert SignalingServers.count_signaling_servers() == 0

      signaling_server_fixture(%{"name" => "zucchini"})
      signaling_server_fixture(%{"name" => "apple"})

      assert SignalingServers.count_signaling_servers() == 2
      assert SignalingServers.count_signaling_servers(search: "zucch") == 1
    end
  end

  describe "get_signaling_server!/1" do
    test "returns the signaling server with applications preloaded" do
      application = application_fixture()
      signaling_server = signaling_server_fixture()
      {:ok, _} = SignalingServers.assign_application(signaling_server.id, application.id)

      loaded = SignalingServers.get_signaling_server!(signaling_server.id)

      assert loaded.id == signaling_server.id
      assert [app] = loaded.applications
      assert app.id == application.id
    end

    test "raises when the signaling server does not exist" do
      assert_raise Ecto.NoResultsError, fn ->
        SignalingServers.get_signaling_server!(Ecto.UUID.generate())
      end
    end
  end

  describe "create_signaling_server/1" do
    test "creates a signaling server with a uuid and empty settings" do
      {:ok, %SignalingServer{} = signaling_server} =
        SignalingServers.create_signaling_server(%{
          "name" => "edge-1",
          "host" => "10.0.0.1:443",
          "country" => "de"
        })

      assert {:ok, _} = Ecto.UUID.cast(signaling_server.id)
      assert signaling_server.name == "edge-1"
      assert signaling_server.host == "10.0.0.1:443"
      assert signaling_server.country == "de"
      assert signaling_server.settings == %{}
      assert signaling_server.load == 0
      assert signaling_server.lock_version == 1
    end

    test "requires a name" do
      {:error, changeset} = SignalingServers.create_signaling_server(%{"host" => "x"})
      assert %{name: ["can't be blank"]} = errors_on(changeset)
    end

    test "requires a host" do
      for attrs <- [%{"name" => "n"}, %{"name" => "n", "host" => ""}] do
        {:error, changeset} = SignalingServers.create_signaling_server(attrs)
        assert %{host: ["can't be blank"]} = errors_on(changeset)
      end

      assert SignalingServers.list_signaling_servers() == []
    end

    test "allows two signaling servers to share a name" do
      signaling_server = signaling_server_fixture(%{"name" => "shared"})

      {:ok, %SignalingServer{} = other} =
        SignalingServers.create_signaling_server(%{
          "name" => "shared",
          "host" => "shared-2.example.test"
        })

      assert other.name == signaling_server.name
      assert other.id != signaling_server.id
    end

    test "rejects a duplicate host" do
      signaling_server = signaling_server_fixture(%{"host" => "10.0.0.1:443"})

      {:error, changeset} =
        SignalingServers.create_signaling_server(%{"name" => "n", "host" => "10.0.0.1:443"})

      assert %{host: ["has already been taken"]} = errors_on(changeset)
      assert signaling_server.id
    end

    test "rejects an unsupported country" do
      {:error, changeset} =
        SignalingServers.create_signaling_server(%{"name" => "n", "country" => "xx"})

      assert %{country: ["is invalid"]} = errors_on(changeset)
    end

    test "commits the server and a SignalingServerAdded event together" do
      {:ok, %SignalingServer{} = signaling_server} =
        SignalingServers.create_signaling_server(%{
          "name" => "edge-1",
          "description" => "edge desc",
          "host" => "10.0.0.1:443",
          "country" => "de",
          "settings" => %{"region" => "eu"}
        })

      assert [stored] = EventStore.get_events([inspect(SignalingServerAdded)], 0)
      assert stored.stream_id == signaling_server.id
      assert stored.version == 1

      assert stored.payload == %SignalingServerAdded{
               stream_id: signaling_server.id,
               id: signaling_server.id,
               name: "edge-1",
               description: "edge desc",
               host: "10.0.0.1:443",
               country: "de",
               settings: %{"region" => "eu"},
               lock_version: 1
             }
    end

    test "a failing create stores no event" do
      _existing = signaling_server_fixture(%{"host" => "10.0.0.1:443"})
      before = EventStore.get_events([inspect(SignalingServerAdded)], 0)

      {:error, _changeset} =
        SignalingServers.create_signaling_server(%{"name" => "n", "host" => "10.0.0.1:443"})

      assert EventStore.get_events([inspect(SignalingServerAdded)], 0) == before
    end
  end

  describe "rename_signaling_server/2" do
    test "renames a signaling server" do
      signaling_server = signaling_server_fixture(%{"name" => "old", "host" => "1.1.1.1"})

      {:ok, updated} = SignalingServers.rename_signaling_server(signaling_server.id, "new")

      assert updated.name == "new"
      assert SignalingServers.get_signaling_server!(signaling_server.id).name == "new"
    end

    test "allows renaming to a name another signaling server already has" do
      _other = signaling_server_fixture(%{"name" => "taken"})
      signaling_server = signaling_server_fixture(%{"name" => "old"})

      {:ok, updated} = SignalingServers.rename_signaling_server(signaling_server.id, "taken")

      assert updated.name == "taken"
      assert SignalingServers.get_signaling_server!(signaling_server.id).name == "taken"
    end

    test "requires a name" do
      signaling_server = signaling_server_fixture()

      {:error, changeset} = SignalingServers.rename_signaling_server(signaling_server.id, "")

      assert %{name: ["can't be blank"]} = errors_on(changeset)
    end

    test "stores a SignalingServerRenamed event with the incremented lock_version" do
      signaling_server = signaling_server_fixture()

      {:ok, updated} =
        SignalingServers.rename_signaling_server(signaling_server.id, "renamed")

      assert updated.lock_version == 2

      assert [stored] = EventStore.get_events([inspect(SignalingServerRenamed)], 0)
      assert stored.stream_id == signaling_server.id
      assert stored.version == 2

      assert stored.payload == %SignalingServerRenamed{
               stream_id: signaling_server.id,
               id: signaling_server.id,
               name: "renamed",
               lock_version: 2
             }
    end

    test "a failing rename stores no event" do
      signaling_server = signaling_server_fixture()

      {:error, _changeset} =
        SignalingServers.rename_signaling_server(signaling_server.id, "")

      assert EventStore.get_events([inspect(SignalingServerRenamed)], 0) == []

      assert SignalingServers.get_signaling_server!(signaling_server.id).name ==
               signaling_server.name
    end
  end

  describe "edit_signaling_server_description/2" do
    test "updates the description" do
      signaling_server = signaling_server_fixture()

      {:ok, updated} =
        SignalingServers.edit_signaling_server_description(signaling_server.id, "new desc")

      assert updated.description == "new desc"

      assert SignalingServers.get_signaling_server!(signaling_server.id).description ==
               "new desc"
    end

    test "stores a SignalingServerDescriptionUpdated event with the incremented lock_version" do
      signaling_server = signaling_server_fixture()

      {:ok, updated} =
        SignalingServers.edit_signaling_server_description(signaling_server.id, "new desc")

      assert updated.lock_version == 2

      assert [stored] =
               EventStore.get_events([inspect(SignalingServerDescriptionUpdated)], 0)

      assert stored.stream_id == signaling_server.id
      assert stored.version == 2

      assert stored.payload == %SignalingServerDescriptionUpdated{
               stream_id: signaling_server.id,
               id: signaling_server.id,
               description: "new desc",
               lock_version: 2
             }
    end
  end

  describe "edit_signaling_server_country/2" do
    test "updates the country" do
      signaling_server = signaling_server_fixture()

      {:ok, updated} =
        SignalingServers.edit_signaling_server_country(signaling_server.id, "jp")

      assert updated.country == "jp"
      assert SignalingServers.get_signaling_server!(signaling_server.id).country == "jp"
    end

    test "clears the country with a blank value" do
      signaling_server = signaling_server_fixture(%{"country" => "de"})

      {:ok, updated} =
        SignalingServers.edit_signaling_server_country(signaling_server.id, "")

      assert updated.country == nil
      assert SignalingServers.get_signaling_server!(signaling_server.id).country == nil
    end

    test "rejects an unsupported country" do
      signaling_server = signaling_server_fixture(%{"country" => "de"})

      {:error, changeset} =
        SignalingServers.edit_signaling_server_country(signaling_server.id, "xx")

      assert %{country: ["is invalid"]} = errors_on(changeset)
      assert SignalingServers.get_signaling_server!(signaling_server.id).country == "de"
    end

    test "stores a SignalingServerCountryUpdated event with the incremented lock_version" do
      signaling_server = signaling_server_fixture()

      {:ok, updated} =
        SignalingServers.edit_signaling_server_country(signaling_server.id, "jp")

      assert updated.lock_version == 2

      assert [stored] =
               EventStore.get_events([inspect(SignalingServerCountryUpdated)], 0)

      assert stored.stream_id == signaling_server.id
      assert stored.version == 2

      assert stored.payload == %SignalingServerCountryUpdated{
               stream_id: signaling_server.id,
               id: signaling_server.id,
               country: "jp",
               lock_version: 2
             }
    end
  end

  describe "update_signaling_server_load/2" do
    test "sets and persists the load" do
      signaling_server = signaling_server_fixture()
      assert signaling_server.load == 0

      {:ok, updated} = SignalingServers.update_signaling_server_load(signaling_server.id, 42)

      assert updated.load == 42
      assert SignalingServers.get_signaling_server!(signaling_server.id).load == 42
    end

    test "accepts the 0 and 100 boundaries" do
      signaling_server = signaling_server_fixture()

      assert {:ok, %{load: 100}} =
               SignalingServers.update_signaling_server_load(signaling_server.id, 100)

      assert {:ok, %{load: 0}} =
               SignalingServers.update_signaling_server_load(signaling_server.id, 0)

      assert SignalingServers.get_signaling_server!(signaling_server.id).load == 0
    end

    test "rejects a load below 0 or above 100 without persisting it" do
      signaling_server = signaling_server_fixture()
      {:ok, _} = SignalingServers.update_signaling_server_load(signaling_server.id, 25)

      for load <- [-1, 101] do
        {:error, changeset} =
          SignalingServers.update_signaling_server_load(signaling_server.id, load)

        assert %{load: [_ | _]} = errors_on(changeset)
        assert SignalingServers.get_signaling_server!(signaling_server.id).load == 25
      end
    end

    test "does not bump lock_version" do
      signaling_server = signaling_server_fixture()

      {:ok, updated} = SignalingServers.update_signaling_server_load(signaling_server.id, 42)

      assert updated.lock_version == 1
      assert SignalingServers.get_signaling_server!(signaling_server.id).lock_version == 1
    end

    test "succeeds on a stale-loaded record and keeps other persisted fields" do
      signaling_server = signaling_server_fixture(%{"name" => "edge"})
      stale = SignalingServers.get_signaling_server!(signaling_server.id)

      {:ok, _} = SignalingServers.rename_signaling_server(signaling_server.id, "renamed")

      {:ok, _} = SignalingServers.update_signaling_server_load(stale, 60)

      persisted = SignalingServers.get_signaling_server!(signaling_server.id)
      assert persisted.load == 60
      assert persisted.name == "renamed"
      assert persisted.lock_version == 2
    end

    test "appends no event" do
      signaling_server = signaling_server_fixture()

      {:ok, _} = SignalingServers.update_signaling_server_load(signaling_server.id, 42)

      assert [stored] =
               all_event_types()
               |> EventStore.get_events(0)
               |> Enum.filter(&(&1.stream_id == signaling_server.id))

      assert stored.event_type == inspect(SignalingServerAdded)
      assert stored.version == 1
    end
  end

  describe "host immutability" do
    test "no update path can change host" do
      signaling_server = signaling_server_fixture(%{"host" => "1.1.1.1"})
      attrs = %{"host" => "9.9.9.9"}

      for changeset <- [
            SignalingServer.name_changeset(signaling_server, Map.put(attrs, "name", "x")),
            SignalingServer.description_changeset(signaling_server, attrs),
            SignalingServer.country_changeset(signaling_server, attrs)
          ] do
        refute Map.has_key?(changeset.changes, :host)
      end

      {:ok, _} = SignalingServers.rename_signaling_server(signaling_server.id, "renamed")
      {:ok, _} = SignalingServers.edit_signaling_server_description(signaling_server.id, "d")
      {:ok, _} = SignalingServers.edit_signaling_server_country(signaling_server.id, "jp")

      assert PortalRepo.get!(SignalingServer, signaling_server.id).host == "1.1.1.1"
    end
  end

  describe "signaling server optimistic locking" do
    test "increments lock_version on each update" do
      signaling_server = signaling_server_fixture()
      assert signaling_server.lock_version == 1

      {:ok, signaling_server} =
        SignalingServers.rename_signaling_server(signaling_server.id, "renamed")

      assert signaling_server.lock_version == 2

      {:ok, signaling_server} =
        SignalingServers.edit_signaling_server_description(signaling_server.id, "desc")

      assert signaling_server.lock_version == 3

      {:ok, signaling_server} =
        SignalingServers.edit_signaling_server_country(signaling_server.id, "jp")

      assert signaling_server.lock_version == 4

      assert SignalingServers.get_signaling_server!(signaling_server.id).lock_version == 4
    end

    test "a stale update returns an error changeset instead of raising" do
      signaling_server = signaling_server_fixture()
      stale = SignalingServers.get_signaling_server!(signaling_server.id)

      {:ok, _} = SignalingServers.rename_signaling_server(signaling_server.id, "renamed")

      assert {:error, changeset} =
               stale
               |> SignalingServer.name_changeset(%{"name" => "stale name"})
               |> PortalRepo.update(stale_error_field: :lock_version)

      assert %{lock_version: ["is stale"]} = errors_on(changeset)
      assert SignalingServers.get_signaling_server!(signaling_server.id).name == "renamed"
    end
  end

  describe "change_signaling_server/2" do
    test "returns a changeset" do
      signaling_server = signaling_server_fixture()

      assert %Ecto.Changeset{} =
               SignalingServers.change_signaling_server(signaling_server)
    end
  end

  describe "assign_application/2 and unassign_application/2" do
    test "assigns an application to a signaling server" do
      application = application_fixture()
      signaling_server = signaling_server_fixture()

      {:ok, updated} =
        SignalingServers.assign_application(signaling_server.id, application.id)

      assert Enum.map(updated.applications, & &1.id) == [application.id]
    end

    test "assigning an application stores an assigned event and bumps lock_version" do
      application = application_fixture()
      signaling_server = signaling_server_fixture()

      {:ok, updated} =
        SignalingServers.assign_application(signaling_server.id, application.id)

      assert updated.lock_version == 2
      assert SignalingServers.get_signaling_server!(signaling_server.id).lock_version == 2

      assert [stored] =
               EventStore.get_events([inspect(SignalingServerAssignedToApplication)], 0)

      assert stored.stream_id == signaling_server.id
      assert stored.version == 2

      assert stored.payload == %SignalingServerAssignedToApplication{
               stream_id: signaling_server.id,
               id: signaling_server.id,
               application_id: application.id,
               lock_version: 2
             }
    end

    test "assigning the same application twice is a no-op but stores a second event" do
      application = application_fixture()
      signaling_server = signaling_server_fixture()

      {:ok, _} = SignalingServers.assign_application(signaling_server.id, application.id)
      {:ok, updated} = SignalingServers.assign_application(signaling_server.id, application.id)

      assert Enum.map(updated.applications, & &1.id) == [application.id]
      assert updated.lock_version == 3

      assert [_, second] =
               EventStore.get_events([inspect(SignalingServerAssignedToApplication)], 0)

      assert second.stream_id == signaling_server.id
      assert second.version == 3

      assert second.payload == %SignalingServerAssignedToApplication{
               stream_id: signaling_server.id,
               id: signaling_server.id,
               application_id: application.id,
               lock_version: 3
             }
    end

    test "assigns the same server to several applications" do
      app1 = application_fixture()
      app2 = application_fixture()
      signaling_server = signaling_server_fixture()

      {:ok, _} = SignalingServers.assign_application(signaling_server.id, app1.id)
      {:ok, updated} = SignalingServers.assign_application(signaling_server.id, app2.id)

      assert Enum.map(updated.applications, & &1.id) |> Enum.sort() ==
               Enum.sort([app1.id, app2.id])
    end

    test "unassigns an application" do
      app1 = application_fixture()
      app2 = application_fixture()
      signaling_server = signaling_server_fixture()

      {:ok, _} = SignalingServers.assign_application(signaling_server.id, app1.id)
      {:ok, _} = SignalingServers.assign_application(signaling_server.id, app2.id)

      {:ok, updated} =
        SignalingServers.unassign_application(signaling_server.id, app1.id)

      assert Enum.map(updated.applications, & &1.id) == [app2.id]
    end

    test "unassigning an application stores an unassigned event and bumps lock_version" do
      app1 = application_fixture()
      app2 = application_fixture()
      signaling_server = signaling_server_fixture()

      {:ok, _} = SignalingServers.assign_application(signaling_server.id, app1.id)
      {:ok, _} = SignalingServers.assign_application(signaling_server.id, app2.id)

      {:ok, updated} =
        SignalingServers.unassign_application(signaling_server.id, app1.id)

      assert updated.lock_version == 4
      assert SignalingServers.get_signaling_server!(signaling_server.id).lock_version == 4

      assert [stored] =
               EventStore.get_events([inspect(SignalingServerUnassignedFromApplication)], 0)

      assert stored.stream_id == signaling_server.id
      assert stored.version == 4

      assert stored.payload == %SignalingServerUnassignedFromApplication{
               stream_id: signaling_server.id,
               id: signaling_server.id,
               application_id: app1.id,
               lock_version: 4
             }
    end

    test "unassigning an application that is not assigned is a no-op but still emits" do
      application = application_fixture()
      signaling_server = signaling_server_fixture()

      {:ok, updated} =
        SignalingServers.unassign_application(signaling_server.id, application.id)

      assert updated.applications == []
      assert updated.lock_version == 2

      assert [stored] =
               EventStore.get_events([inspect(SignalingServerUnassignedFromApplication)], 0)

      assert stored.stream_id == signaling_server.id

      assert stored.payload == %SignalingServerUnassignedFromApplication{
               stream_id: signaling_server.id,
               id: signaling_server.id,
               application_id: application.id,
               lock_version: 2
             }
    end

    test "assigned_to_application?/2 reports the assignment" do
      application = application_fixture()
      signaling_server = signaling_server_fixture()

      refute SignalingServers.assigned_to_application?(signaling_server.id, application.id)

      {:ok, _} = SignalingServers.assign_application(signaling_server.id, application.id)

      assert SignalingServers.assigned_to_application?(signaling_server.id, application.id)
    end

    test "deleting an application removes its assignments" do
      application = application_fixture()
      signaling_server = signaling_server_fixture()
      {:ok, _} = SignalingServers.assign_application(signaling_server.id, application.id)

      PortalRepo.delete!(application)

      refute SignalingServers.assigned_to_application?(signaling_server.id, application.id)
      assert SignalingServers.get_signaling_server!(signaling_server.id).applications == []
    end
  end

  describe "signaling server event new/1 and new/2" do
    test "SignalingServerAdded maps all fields from the signaling server" do
      signaling_server = %SignalingServer{
        id: Ecto.UUID.generate(),
        lock_version: 1,
        name: "edge-1",
        description: "desc",
        host: "10.0.0.1:443",
        country: "de",
        settings: %{"region" => "eu"}
      }

      assert SignalingServerAdded.new(signaling_server) == %SignalingServerAdded{
               stream_id: signaling_server.id,
               id: signaling_server.id,
               name: "edge-1",
               description: "desc",
               host: "10.0.0.1:443",
               country: "de",
               settings: %{"region" => "eu"},
               lock_version: 1
             }
    end

    test "SignalingServerRenamed maps the new name and lock_version" do
      signaling_server = %SignalingServer{
        id: Ecto.UUID.generate(),
        lock_version: 2,
        name: "renamed"
      }

      assert SignalingServerRenamed.new(signaling_server) == %SignalingServerRenamed{
               stream_id: signaling_server.id,
               id: signaling_server.id,
               name: "renamed",
               lock_version: 2
             }
    end

    test "SignalingServerDescriptionUpdated maps the new description and lock_version" do
      signaling_server = %SignalingServer{
        id: Ecto.UUID.generate(),
        lock_version: 3,
        description: "new desc"
      }

      assert SignalingServerDescriptionUpdated.new(signaling_server) ==
               %SignalingServerDescriptionUpdated{
                 stream_id: signaling_server.id,
                 id: signaling_server.id,
                 description: "new desc",
                 lock_version: 3
               }
    end

    test "SignalingServerCountryUpdated maps the new country and lock_version" do
      signaling_server = %SignalingServer{
        id: Ecto.UUID.generate(),
        lock_version: 4,
        country: "jp"
      }

      assert SignalingServerCountryUpdated.new(signaling_server) ==
               %SignalingServerCountryUpdated{
                 stream_id: signaling_server.id,
                 id: signaling_server.id,
                 country: "jp",
                 lock_version: 4
               }
    end

    test "SignalingServerAssignedToApplication maps server fields and application_id" do
      signaling_server = %SignalingServer{
        id: Ecto.UUID.generate(),
        lock_version: 2,
        name: "edge-1"
      }

      application_id = Ecto.UUID.generate()

      assert SignalingServerAssignedToApplication.new(signaling_server, application_id) ==
               %SignalingServerAssignedToApplication{
                 stream_id: signaling_server.id,
                 id: signaling_server.id,
                 application_id: application_id,
                 lock_version: 2
               }
    end

    test "SignalingServerUnassignedFromApplication maps server fields and application_id" do
      signaling_server = %SignalingServer{
        id: Ecto.UUID.generate(),
        lock_version: 4,
        name: "edge-1"
      }

      application_id = Ecto.UUID.generate()

      assert SignalingServerUnassignedFromApplication.new(signaling_server, application_id) ==
               %SignalingServerUnassignedFromApplication{
                 stream_id: signaling_server.id,
                 id: signaling_server.id,
                 application_id: application_id,
                 lock_version: 4
               }
    end
  end

  describe "list_signaling_server_api_keys/1" do
    test "returns the server's keys ordered by name" do
      signaling_server = signaling_server_fixture()
      b_key = signaling_server_api_key_fixture(signaling_server, %{"name" => "b-key"})
      a_key = signaling_server_api_key_fixture(signaling_server, %{"name" => "a-key"})
      _other = signaling_server_api_key_fixture(signaling_server_fixture())

      keys = SignalingServers.list_signaling_server_api_keys(signaling_server.id)

      assert Enum.map(keys, & &1.id) == [a_key.id, b_key.id]
    end
  end

  describe "get_signaling_server_api_key!/1" do
    test "returns the key and raises when missing" do
      key = signaling_server_api_key_fixture(signaling_server_fixture())

      assert SignalingServers.get_signaling_server_api_key!(key.id).id == key.id

      assert_raise Ecto.NoResultsError, fn ->
        SignalingServers.get_signaling_server_api_key!(Ecto.UUID.generate())
      end
    end
  end

  describe "get_signaling_server_api_key_by_prefix/1" do
    test "returns the key carrying the prefix" do
      key = signaling_server_api_key_fixture(signaling_server_fixture())

      assert {:ok, %ApiKey{} = found} =
               SignalingServers.get_signaling_server_api_key_by_prefix(key.prefix)

      assert found.id == key.id
    end

    test "returns {:error, :not_found} when no key carries the prefix" do
      assert SignalingServers.get_signaling_server_api_key_by_prefix(
               "sigak_" <> Ecto.UUID.generate()
             ) ==
               {:error, :not_found}
    end

    test "returns {:error, :not_found} for a disabled key" do
      key = signaling_server_api_key_fixture(signaling_server_fixture())
      {:ok, key} = SignalingServers.disable_signaling_server_api_key(key.id)

      assert SignalingServers.get_signaling_server_api_key_by_prefix(key.prefix) ==
               {:error, :not_found}
    end
  end

  describe "create_signaling_server_api_key/1" do
    test "creates a key with defaults and returns the plaintext secret once" do
      signaling_server = signaling_server_fixture()

      {:ok, %ApiKey{} = api_key} =
        SignalingServers.create_signaling_server_api_key(%{
          "name" => "node-agent",
          "signaling_server_id" => signaling_server.id
        })

      assert {:ok, _} = Ecto.UUID.cast(api_key.id)
      assert api_key.name == "node-agent"
      assert api_key.signaling_server_id == signaling_server.id
      assert api_key.enabled == true
      assert api_key.lock_version == 1
      assert api_key.prefix =~ ~r/^sigak_[0-9a-f-]{36}$/
      assert api_key.plaintext_key =~ ~r/^sigak_/
      assert String.starts_with?(api_key.plaintext_key, api_key.prefix <> "_")
      assert api_key.hashed_api_key != api_key.plaintext_key

      loaded = SignalingServers.get_signaling_server_api_key!(api_key.id)
      assert loaded.plaintext_key == nil
      assert loaded.hashed_api_key == api_key.hashed_api_key
    end

    test "persists only the bcrypt hash of the secret" do
      signaling_server = signaling_server_fixture()

      {:ok, api_key} =
        SignalingServers.create_signaling_server_api_key(%{
          "name" => "n",
          "signaling_server_id" => signaling_server.id
        })

      assert ApiKeySecret.verify(api_key.plaintext_key, api_key.hashed_api_key)
    end

    test "requires a name and a signaling_server_id" do
      {:error, changeset} = SignalingServers.create_signaling_server_api_key(%{})

      assert %{name: ["can't be blank"], signaling_server_id: ["can't be blank"]} =
               errors_on(changeset)
    end

    test "rejects a missing signaling server" do
      assert_raise Ecto.ConstraintError, fn ->
        SignalingServers.create_signaling_server_api_key(%{
          "name" => "n",
          "signaling_server_id" => Ecto.UUID.generate()
        })
      end
    end

    test "allows two keys on the same server to share a name" do
      signaling_server = signaling_server_fixture()
      first = signaling_server_api_key_fixture(signaling_server, %{"name" => "node-agent"})

      {:ok, %ApiKey{} = second} =
        SignalingServers.create_signaling_server_api_key(%{
          "name" => "node-agent",
          "signaling_server_id" => signaling_server.id
        })

      assert second.name == first.name
      assert second.id != first.id
    end

    test "enforces the prefix unique constraint" do
      signaling_server = signaling_server_fixture()
      existing = signaling_server_api_key_fixture(signaling_server)

      {:error, changeset} =
        %ApiKey{}
        |> ApiKey.changeset(%{
          "name" => "other",
          "signaling_server_id" => signaling_server.id
        })
        |> Ecto.Changeset.put_change(:prefix, existing.prefix)
        |> Ecto.Changeset.put_change(:hashed_api_key, "another-hash")
        |> PortalRepo.insert()

      assert %{prefix: ["has already been taken"]} = errors_on(changeset)
    end

    test "enforces the hashed secret unique constraint per server" do
      signaling_server = signaling_server_fixture()
      existing = signaling_server_api_key_fixture(signaling_server)

      {:error, changeset} =
        %ApiKey{}
        |> ApiKey.changeset(%{
          "name" => "other",
          "signaling_server_id" => signaling_server.id
        })
        |> Ecto.Changeset.put_change(:prefix, "sigak_" <> Ecto.UUID.generate())
        |> Ecto.Changeset.put_change(:hashed_api_key, existing.hashed_api_key)
        |> PortalRepo.insert()

      assert %{hashed_api_key: ["has already been taken"]} = errors_on(changeset)
    end
  end

  describe "signaling server api key field updates" do
    test "rename, description edit, and enable/disable bump lock_version" do
      key = signaling_server_api_key_fixture(signaling_server_fixture())
      assert key.lock_version == 1

      {:ok, key} = SignalingServers.rename_signaling_server_api_key(key.id, "renamed")
      assert key.name == "renamed"
      assert key.lock_version == 2

      {:ok, key} =
        SignalingServers.edit_signaling_server_api_key_description(key.id, "new desc")

      assert key.description == "new desc"
      assert key.lock_version == 3

      {:ok, key} = SignalingServers.disable_signaling_server_api_key(key.id)
      assert key.enabled == false
      assert key.lock_version == 4

      {:ok, key} = SignalingServers.enable_signaling_server_api_key(key.id)
      assert key.enabled == true
      assert key.lock_version == 5

      assert SignalingServers.get_signaling_server_api_key!(key.id).lock_version == 5
    end

    test "rename requires a name" do
      key = signaling_server_api_key_fixture(signaling_server_fixture())

      {:error, changeset} = SignalingServers.rename_signaling_server_api_key(key.id, "")

      assert %{name: ["can't be blank"]} = errors_on(changeset)
    end

    test "a stale update returns an error changeset instead of raising" do
      key = signaling_server_api_key_fixture(signaling_server_fixture())
      stale = SignalingServers.get_signaling_server_api_key!(key.id)

      {:ok, _} = SignalingServers.rename_signaling_server_api_key(key.id, "renamed")

      assert {:error, changeset} =
               stale
               |> ApiKey.name_changeset(%{"name" => "stale name"})
               |> PortalRepo.update(stale_error_field: :lock_version)

      assert %{lock_version: ["is stale"]} = errors_on(changeset)
      assert SignalingServers.get_signaling_server_api_key!(key.id).name == "renamed"
    end

    test "no update path can change the hashed secret" do
      key = signaling_server_api_key_fixture(signaling_server_fixture())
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

  describe "change_signaling_server_api_key/2" do
    test "returns a changeset" do
      key = signaling_server_api_key_fixture(signaling_server_fixture())
      assert %Ecto.Changeset{} = SignalingServers.change_signaling_server_api_key(key)
    end
  end

  defp all_event_types do
    [
      inspect(SignalingServerAdded),
      inspect(SignalingServerRenamed),
      inspect(SignalingServerDescriptionUpdated),
      inspect(SignalingServerCountryUpdated),
      inspect(SignalingServerAssignedToApplication),
      inspect(SignalingServerUnassignedFromApplication)
    ]
  end
end
