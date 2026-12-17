defmodule VideoConference.AdminPortal.SignalingServicesTest do
  use VideoConference.DataCase, async: false

  alias VideoConference.AdminPortal.SignalingServices
  alias VideoConference.AdminPortal.SignalingServices.SignalingServiceApp
  alias VideoConference.Repo

  import VideoConference.SignalingServicesFixtures

  describe "list_apps/1" do
    test "returns all apps including disabled ones, ordered by name" do
      app_fixture(%{"name" => "zzz"}) |> SignalingServices.enable_app()
      app_fixture(%{"name" => "aaa"}) |> SignalingServices.enable_app()
      app_fixture(%{"name" => "mmm"})

      apps = SignalingServices.list_apps()

      assert [
               %SignalingServiceApp{name: "aaa"},
               %SignalingServiceApp{name: "mmm"},
               %SignalingServiceApp{name: "zzz"}
             ] = apps
    end

    test "filters by search substring" do
      app_fixture(%{"name" => "billing"})
      app_fixture(%{"name" => "metrics"})

      assert [%SignalingServiceApp{name: "billing"}] =
               SignalingServices.list_apps(search: "bill")

      assert [] = SignalingServices.list_apps(search: "nope")
    end
  end

  describe "get_app!/1" do
    test "returns the app with the given id" do
      app = app_fixture()
      assert SignalingServices.get_app!(app.id).id == app.id
    end

    test "raises for an unknown id" do
      assert_raise Ecto.NoResultsError, fn ->
        SignalingServices.get_app!(Ecto.UUID.generate())
      end
    end

    test "returns a disabled app" do
      app = app_fixture()

      assert %SignalingServiceApp{id: id, enabled: false} =
               SignalingServices.get_app!(app.id)

      assert id == app.id
    end
  end

  describe "create_app/1" do
    test "persists an app with the submitted custom id" do
      id = Ecto.UUID.generate()

      assert {:ok, %SignalingServiceApp{} = app} =
               SignalingServices.create_app(%{
                 "id" => id,
                 "name" => "prod",
                 "host" => "https://signaling.example.com",
                 "channel_name" => "phone_call"
               })

      assert app.id == id
      assert app.name == "prod"
      assert app.host == "https://signaling.example.com"
      assert app.channel_name == "phone_call"
      assert app.self == false
      assert app.enabled == false
      assert app.lock_version == 1
    end

    test "requires id, name, host, and channel_name" do
      assert {:error, changeset} = SignalingServices.create_app(%{})
      errors = errors_on(changeset)
      assert errors.id == ["can't be blank"]
      assert errors.name == ["can't be blank"]
      assert errors.host == ["can't be blank"]
      assert errors.channel_name == ["can't be blank"]
    end

    test "accepts a non-UUID string id" do
      assert {:ok, %SignalingServiceApp{id: "my-remote-app-1"}} =
               SignalingServices.create_app(%{
                 "id" => "my-remote-app-1",
                 "name" => unique_app_name(),
                 "host" => "https://signaling.example.com",
                 "channel_name" => "phone_call"
               })
    end

    test "rejects a host without a scheme" do
      assert {:error, changeset} =
               SignalingServices.create_app(%{
                 "id" => Ecto.UUID.generate(),
                 "name" => unique_app_name(),
                 "host" => "signaling.example.com",
                 "channel_name" => "phone_call"
               })

      assert %{host: [_ | _]} = errors_on(changeset)
    end

    test "accepts an http host for local deployments" do
      assert {:ok, %SignalingServiceApp{host: "http://localhost:4000"}} =
               SignalingServices.create_app(%{
                 "id" => Ecto.UUID.generate(),
                 "name" => unique_app_name(),
                 "host" => "http://localhost:4000",
                 "channel_name" => "phone_call"
               })
    end

    test "rejects an unknown channel_name" do
      assert {:error, changeset} =
               SignalingServices.create_app(%{
                 "id" => Ecto.UUID.generate(),
                 "name" => unique_app_name(),
                 "host" => "https://signaling.example.com",
                 "channel_name" => "bogus_channel"
               })

      assert %{channel_name: ["is invalid"]} = errors_on(changeset)
    end

    test "accepts both channel names" do
      for channel_name <- SignalingServices.channel_names() do
        assert {:ok, %SignalingServiceApp{channel_name: ^channel_name}} =
                 SignalingServices.create_app(%{
                   "id" => Ecto.UUID.generate(),
                   "name" => unique_app_name(),
                   "host" => "https://signaling.example.com",
                   "channel_name" => channel_name
                 })
      end
    end

    test "allows a duplicate name" do
      app = app_fixture()

      assert {:ok, %SignalingServiceApp{name: name}} =
               SignalingServices.create_app(%{
                 "id" => Ecto.UUID.generate(),
                 "name" => app.name,
                 "host" => "https://other.example.com",
                 "channel_name" => "phone_call"
               })

      assert name == app.name
    end

    test "rejects a duplicate id" do
      app = app_fixture()

      assert {:error, changeset} =
               SignalingServices.create_app(%{
                 "id" => app.id,
                 "name" => unique_app_name(),
                 "host" => "https://other.example.com",
                 "channel_name" => "phone_call"
               })

      assert %{id: ["has already been taken"]} = errors_on(changeset)
    end
  end

  describe "rename_app/2" do
    test "renames an app and increments lock_version" do
      app = app_fixture()

      assert {:ok, %SignalingServiceApp{} = renamed} =
               SignalingServices.rename_app(app.id, "new name")

      assert renamed.name == "new name"
      assert renamed.lock_version == app.lock_version + 1
    end

    test "rejects a blank name" do
      app = app_fixture()

      assert {:error, changeset} = SignalingServices.rename_app(app, "")
      assert %{name: ["can't be blank"]} = errors_on(changeset)
    end

    test "fails with a lock_version error on a stale copy" do
      app = app_fixture()
      assert {:ok, _} = SignalingServices.rename_app(app.id, "first write")

      assert {:error, changeset} = SignalingServices.rename_app(app, "second write")
      assert %{lock_version: [_ | _]} = errors_on(changeset)
    end
  end

  describe "edit_app_description/2" do
    test "updates only the description" do
      app = app_fixture(%{"name" => "prod", "description" => "old"})

      assert {:ok, %SignalingServiceApp{} = updated} =
               SignalingServices.edit_app_description(app.id, "new desc")

      assert updated.description == "new desc"
      assert updated.name == "prod"
      assert updated.channel_name == app.channel_name
      assert updated.lock_version == app.lock_version + 1
    end
  end

  describe "edit_app_host/2" do
    test "updates only the host" do
      app = app_fixture(%{"name" => "prod"})

      assert {:ok, %SignalingServiceApp{} = updated} =
               SignalingServices.edit_app_host(app.id, "https://new.example.com:8443")

      assert updated.host == "https://new.example.com:8443"
      assert updated.id == app.id
      assert updated.name == "prod"
    end

    test "rejects a host without a scheme" do
      app = app_fixture()

      assert {:error, changeset} = SignalingServices.edit_app_host(app, "no-scheme")
      assert %{host: [_ | _]} = errors_on(changeset)
    end
  end

  describe "channel_name" do
    test "channel_names/0 returns the fixed list" do
      assert SignalingServices.channel_names() ==
               ~w(shared_link_conference phone_call)
    end

    test "no update path changes channel_name" do
      app = app_fixture(%{"channel_name" => "phone_call"})

      assert {:ok, app} = SignalingServices.rename_app(app, "renamed")
      assert {:ok, app} = SignalingServices.edit_app_description(app, "desc")
      assert {:ok, app} = SignalingServices.edit_app_host(app, "https://new.example.com")
      assert {:ok, app} = SignalingServices.mark_app_self(app)
      assert {:ok, app} = SignalingServices.enable_app(app)

      assert Repo.get(SignalingServiceApp, app.id).channel_name == "phone_call"
    end
  end

  describe "change_app/2" do
    test "returns a changeset" do
      assert %Ecto.Changeset{data: %SignalingServiceApp{}} =
               SignalingServices.change_app(%SignalingServiceApp{})
    end
  end

  describe "app enabled flag" do
    test "apps are created disabled" do
      app = app_fixture()

      assert app.enabled == false
    end

    test "enable_app/1 enables the app" do
      app = app_fixture()

      assert {:ok, %SignalingServiceApp{enabled: true}} =
               SignalingServices.enable_app(app)

      assert Repo.get(SignalingServiceApp, app.id).enabled == true
    end

    test "disable_app/1 disables the app" do
      app = app_fixture()
      assert {:ok, app} = SignalingServices.enable_app(app)

      assert {:ok, %SignalingServiceApp{enabled: false}} =
               SignalingServices.disable_app(app)

      assert Repo.get(SignalingServiceApp, app.id).enabled == false
    end

    test "enable_app/1 fails with a lock_version error on a stale copy" do
      app = app_fixture()
      assert {:ok, _} = SignalingServices.rename_app(app.id, "first write")

      assert {:error, changeset} = SignalingServices.enable_app(app)
      assert %{lock_version: [_ | _]} = errors_on(changeset)
    end
  end

  describe "self flag" do
    test "create_app/1 creates the app with self false" do
      app = app_fixture()

      assert app.self == false
    end

    test "mark_app_self/1 marks the app and increments lock_version" do
      app = app_fixture()

      assert {:ok, %SignalingServiceApp{} = marked} =
               SignalingServices.mark_app_self(app.id)

      assert marked.self == true
      assert marked.lock_version == app.lock_version + 1
    end

    test "mark_app_self/1 is idempotent on the self app" do
      app = app_fixture()
      assert {:ok, marked} = SignalingServices.mark_app_self(app)

      assert {:ok, %SignalingServiceApp{self: true}} =
               SignalingServices.mark_app_self(marked)
    end

    test "mark_app_self/1 fails when another app on the same channel is already self" do
      app = app_fixture(%{"channel_name" => "phone_call"})
      other = app_fixture(%{"channel_name" => "phone_call"})
      assert {:ok, _} = SignalingServices.mark_app_self(app)

      assert {:error, changeset} = SignalingServices.mark_app_self(other)

      assert %{self: ["only one app per channel can be marked as self"]} =
               errors_on(changeset)

      assert SignalingServices.get_app!(other.id).self == false
    end

    test "self apps on different channels coexist" do
      app = app_fixture(%{"channel_name" => "shared_link_conference"})
      other = app_fixture(%{"channel_name" => "phone_call"})

      assert {:ok, %SignalingServiceApp{self: true}} =
               SignalingServices.mark_app_self(app)

      assert {:ok, %SignalingServiceApp{self: true}} =
               SignalingServices.mark_app_self(other)
    end

    test "unmark_app_self/1 frees the channel's self slot" do
      app = app_fixture()
      other = app_fixture()

      assert {:ok, marked} = SignalingServices.mark_app_self(app)

      assert {:ok, %SignalingServiceApp{self: false}} =
               SignalingServices.unmark_app_self(marked)

      assert {:ok, %SignalingServiceApp{self: true}} =
               SignalingServices.mark_app_self(other)
    end

    test "a disabled self app still holds the flag" do
      app = app_fixture()
      other = app_fixture()

      assert {:ok, %SignalingServiceApp{self: true, enabled: false}} =
               SignalingServices.mark_app_self(app)

      assert {:error, changeset} = SignalingServices.mark_app_self(other)

      assert %{self: ["only one app per channel can be marked as self"]} =
               errors_on(changeset)

      assert SignalingServices.get_app!(other.id).self == false
    end

    test "mark_app_self/1 fails with a lock_version error on a stale copy" do
      app = app_fixture()
      assert {:ok, _} = SignalingServices.rename_app(app.id, "first write")

      assert {:error, changeset} = SignalingServices.mark_app_self(app)
      assert %{lock_version: [_ | _]} = errors_on(changeset)
    end
  end
end
