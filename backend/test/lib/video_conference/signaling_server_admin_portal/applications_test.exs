defmodule VideoConference.SignalingServerAdminPortal.ApplicationsTest do
  use VideoConference.DataCase, async: false

  alias VideoConference.SignalingServerAdminPortal.Applications

  alias VideoConference.SignalingServerAdminPortal.Applications.{
    Application,
    ApplicationDescriptionUpdated,
    ApplicationAdded,
    ApplicationDisabled,
    ApplicationEnabled,
    ApplicationRenamed
  }

  alias VideoConference.SignalingServerAdminPortal.EventStore
  alias VideoConference.SignalingServerAdminPortal.Repo, as: PortalRepo

  import VideoConference.SignalingServerAdminPortalFixtures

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
end
