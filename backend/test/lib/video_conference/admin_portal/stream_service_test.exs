defmodule VideoConference.AdminPortal.StreamServiceTest do
  use VideoConference.DataCase, async: false

  alias VideoConference.AdminPortal.StreamService
  alias VideoConference.AdminPortal.StreamService.StreamServiceApp
  alias VideoConference.AdminPortal.StreamService.StreamServiceAppApiKey
  alias VideoConference.AdminPortal.StreamService.KeyEncryption

  import VideoConference.StreamServiceFixtures

  describe "list_apps/1" do
    test "returns all apps including disabled ones, ordered by name" do
      app_fixture(%{"name" => "zzz"}) |> StreamService.enable_app()
      app_fixture(%{"name" => "aaa"}) |> StreamService.enable_app()
      app_fixture(%{"name" => "mmm"})

      apps = StreamService.list_apps()

      assert [
               %StreamServiceApp{name: "aaa"},
               %StreamServiceApp{name: "mmm"},
               %StreamServiceApp{name: "zzz"}
             ] = apps
    end

    test "filters by search substring" do
      app_fixture(%{"name" => "billing"})
      app_fixture(%{"name" => "metrics"})

      assert [%StreamServiceApp{name: "billing"}] =
               StreamService.list_apps(search: "bill")

      assert [] = StreamService.list_apps(search: "nope")
    end
  end

  describe "get_app!/1" do
    test "returns the app with the given id" do
      app = app_fixture()
      assert StreamService.get_app!(app.id).id == app.id
    end

    test "raises for an unknown id" do
      assert_raise Ecto.NoResultsError, fn -> StreamService.get_app!(Ecto.UUID.generate()) end
    end

    test "returns a disabled app" do
      app = app_fixture()

      assert %StreamServiceApp{id: id, enabled: false} = StreamService.get_app!(app.id)
      assert id == app.id
    end
  end

  describe "create_app/1" do
    test "persists an app with the submitted custom id" do
      id = Ecto.UUID.generate()

      assert {:ok, %StreamServiceApp{} = app} =
               StreamService.create_app(%{
                 "id" => id,
                 "name" => "prod",
                 "host" => "https://stream.example.com"
               })

      assert app.id == id
      assert app.name == "prod"
      assert app.host == "https://stream.example.com"
      assert app.lock_version == 1
    end

    test "requires id, name, and host" do
      assert {:error, changeset} = StreamService.create_app(%{})
      errors = errors_on(changeset)
      assert errors.id == ["can't be blank"]
      assert errors.name == ["can't be blank"]
      assert errors.host == ["can't be blank"]
    end

    test "rejects a malformed id" do
      assert {:error, changeset} =
               StreamService.create_app(%{
                 "id" => "not-a-uuid",
                 "name" => unique_app_name(),
                 "host" => "https://stream.example.com"
               })

      assert %{id: ["must be a UUID"]} = errors_on(changeset)
    end

    test "rejects a host without a scheme" do
      assert {:error, changeset} =
               StreamService.create_app(%{
                 "id" => Ecto.UUID.generate(),
                 "name" => unique_app_name(),
                 "host" => "stream.example.com"
               })

      assert %{host: [_ | _]} = errors_on(changeset)
    end

    test "accepts an http host for local deployments" do
      assert {:ok, %StreamServiceApp{host: "http://localhost:4000"}} =
               StreamService.create_app(%{
                 "id" => Ecto.UUID.generate(),
                 "name" => unique_app_name(),
                 "host" => "http://localhost:4000"
               })
    end

    test "rejects a duplicate name among live apps" do
      app = app_fixture()

      assert {:error, changeset} =
               StreamService.create_app(%{
                 "id" => Ecto.UUID.generate(),
                 "name" => app.name,
                 "host" => "https://other.example.com"
               })

      assert %{name: ["has already been taken"]} = errors_on(changeset)
    end

    test "rejects a duplicate id" do
      app = app_fixture()

      assert {:error, changeset} =
               StreamService.create_app(%{
                 "id" => app.id,
                 "name" => unique_app_name(),
                 "host" => "https://other.example.com"
               })

      assert %{id: ["has already been taken"]} = errors_on(changeset)
    end

    test "rejects a name taken by a disabled app" do
      app_fixture(%{"name" => "recycled"})

      assert {:error, changeset} =
               StreamService.create_app(%{
                 "id" => Ecto.UUID.generate(),
                 "name" => "recycled",
                 "host" => "https://stream.example.com"
               })

      assert %{name: ["has already been taken"]} = errors_on(changeset)
    end
  end

  describe "rename_app/2" do
    test "renames an app and increments lock_version" do
      app = app_fixture()

      assert {:ok, %StreamServiceApp{} = renamed} = StreamService.rename_app(app.id, "new name")

      assert renamed.name == "new name"
      assert renamed.lock_version == app.lock_version + 1
    end

    test "rejects a blank name" do
      app = app_fixture()

      assert {:error, changeset} = StreamService.rename_app(app, "")
      assert %{name: ["can't be blank"]} = errors_on(changeset)
    end

    test "rejects renaming to a taken name" do
      app = app_fixture()
      other = app_fixture()

      assert {:error, changeset} = StreamService.rename_app(app, other.name)
      assert %{name: ["has already been taken"]} = errors_on(changeset)
    end

    test "fails with a lock_version error on a stale copy" do
      app = app_fixture()
      assert {:ok, _} = StreamService.rename_app(app.id, "first write")

      assert {:error, changeset} = StreamService.rename_app(app, "second write")
      assert %{lock_version: [_ | _]} = errors_on(changeset)
    end
  end

  describe "edit_app_host/2" do
    test "updates only the host" do
      app = app_fixture(%{"name" => "prod"})

      assert {:ok, %StreamServiceApp{} = updated} =
               StreamService.edit_app_host(app.id, "https://new.example.com:8443")

      assert updated.host == "https://new.example.com:8443"
      assert updated.id == app.id
      assert updated.name == "prod"
    end

    test "rejects a host without a scheme" do
      app = app_fixture()

      assert {:error, changeset} = StreamService.edit_app_host(app, "no-scheme")
      assert %{host: [_ | _]} = errors_on(changeset)
    end
  end

  describe "change_app/2" do
    test "returns a changeset" do
      assert %Ecto.Changeset{data: %StreamServiceApp{}} =
               StreamService.change_app(%StreamServiceApp{})
    end
  end

  describe "app enabled flag" do
    test "apps are created disabled" do
      app = app_fixture()

      assert app.enabled == false
    end

    test "enable_app/1 enables the app" do
      app = app_fixture()

      assert {:ok, %StreamServiceApp{enabled: true}} = StreamService.enable_app(app)
      assert Repo.get(StreamServiceApp, app.id).enabled == true
    end

    test "disable_app/1 disables the app" do
      app = app_fixture()
      assert {:ok, app} = StreamService.enable_app(app)

      assert {:ok, %StreamServiceApp{enabled: false}} = StreamService.disable_app(app)
      assert Repo.get(StreamServiceApp, app.id).enabled == false
    end

    test "enable_app/1 fails with a lock_version error on a stale copy" do
      app = app_fixture()
      assert {:ok, _} = StreamService.rename_app(app.id, "first write")

      assert {:error, changeset} = StreamService.enable_app(app)
      assert %{lock_version: [_ | _]} = errors_on(changeset)
    end
  end

  describe "api keys" do
    test "create_api_key/1 stores the secret encrypted" do
      app = app_fixture()

      assert {:ok, %StreamServiceAppApiKey{} = key} =
               StreamService.create_api_key(%{
                 "name" => "prod",
                 "api_key" => "aak_plaintext_secret",
                 "stream_service_app_id" => app.id
               })

      assert key.api_key != "aak_plaintext_secret"
      assert key.api_key != nil
      assert {:ok, "aak_plaintext_secret"} = KeyEncryption.decrypt(key.api_key)
    end

    test "create_api_key/1 requires name, api_key, and app id" do
      assert {:error, changeset} = StreamService.create_api_key(%{})

      errors = errors_on(changeset)
      assert errors.name == ["can't be blank"]
      assert errors.api_key == ["can't be blank"]
      assert errors.stream_service_app_id == ["can't be blank"]
    end

    test "list_api_keys/1 returns only the app's live keys" do
      app = app_fixture()
      other_app = app_fixture()
      key = api_key_fixture(app, %{"name" => "mine"})
      _other = api_key_fixture(other_app)
      deleted = api_key_fixture(app, %{"name" => "gone", "enabled" => false})
      {:ok, _} = StreamService.delete_api_key(deleted)

      assert [%StreamServiceAppApiKey{id: id}] = StreamService.list_api_keys(app.id)
      assert id == key.id
    end

    test "get_api_key!/1 raises for a deleted key" do
      app = app_fixture()
      key = api_key_fixture(app)
      {:ok, _} = StreamService.delete_api_key(key)

      assert_raise Ecto.NoResultsError, fn -> StreamService.get_api_key!(key.id) end
    end

    test "rename_api_key/2 renames without touching the secret" do
      app = app_fixture()
      key = api_key_fixture(app, %{"api_key" => "aak_unchanged"})

      assert {:ok, %StreamServiceAppApiKey{} = renamed} =
               StreamService.rename_api_key(key, "renamed")

      assert renamed.name == "renamed"
      assert renamed.api_key == key.api_key
      assert renamed.lock_version == key.lock_version + 1
    end

    test "rename_api_key/2 fails on a stale copy" do
      app = app_fixture()
      key = api_key_fixture(app)
      assert {:ok, _} = StreamService.rename_api_key(key, "first")

      assert {:error, changeset} = StreamService.rename_api_key(key, "second")
      assert %{lock_version: [_ | _]} = errors_on(changeset)
    end

    test "delete_api_key/1 soft-deletes and wipes the secret" do
      app = app_fixture()
      key = api_key_fixture(app)

      assert {:ok, %StreamServiceAppApiKey{} = deleted} =
               StreamService.delete_api_key(key)

      assert deleted.deleted_at != nil

      row = Repo.get(StreamServiceAppApiKey, key.id)
      assert row.deleted_at != nil
      assert row.api_key == nil
    end

    test "create_api_key/1 defaults enabled to true" do
      app = app_fixture()

      assert {:ok, %StreamServiceAppApiKey{enabled: true}} =
               StreamService.create_api_key(%{
                 "name" => "prod",
                 "api_key" => "aak_secret",
                 "stream_service_app_id" => app.id
               })
    end

    test "create_api_key/1 allows only one enabled key per app" do
      app = app_fixture()
      _enabled = api_key_fixture(app, %{"enabled" => true})

      assert {:error, changeset} =
               StreamService.create_api_key(%{
                 "name" => "second",
                 "api_key" => "aak_second",
                 "enabled" => true,
                 "stream_service_app_id" => app.id
               })

      assert %{enabled: ["only one enabled API key per app is allowed"]} =
               errors_on(changeset)

      assert {:ok, %StreamServiceAppApiKey{enabled: false}} =
               StreamService.create_api_key(%{
                 "name" => "second",
                 "api_key" => "aak_second",
                 "enabled" => false,
                 "stream_service_app_id" => app.id
               })
    end

    test "enable_api_key/1 enables a key and increments lock_version" do
      app = app_fixture()
      key = api_key_fixture(app, %{"enabled" => false})

      assert {:ok, %StreamServiceAppApiKey{} = enabled} = StreamService.enable_api_key(key)

      assert enabled.enabled == true
      assert enabled.lock_version == key.lock_version + 1
    end

    test "enable_api_key/1 fails when another key is already enabled" do
      app = app_fixture()
      _enabled = api_key_fixture(app, %{"enabled" => true})
      disabled = api_key_fixture(app, %{"enabled" => false})

      assert {:error, changeset} = StreamService.enable_api_key(disabled)

      assert %{enabled: ["only one enabled API key per app is allowed"]} =
               errors_on(changeset)

      assert StreamService.get_api_key!(disabled.id).enabled == false
    end

    test "disable_api_key/1 disables a key" do
      app = app_fixture()
      key = api_key_fixture(app, %{"enabled" => true})

      assert {:ok, %StreamServiceAppApiKey{enabled: false}} =
               StreamService.disable_api_key(key.id)
    end

    test "a deleted key frees the enabled slot" do
      app = app_fixture()
      key = api_key_fixture(app, %{"enabled" => true})
      {:ok, _} = StreamService.delete_api_key(key)

      assert {:ok, %StreamServiceAppApiKey{enabled: true}} =
               StreamService.create_api_key(%{
                 "name" => "replacement",
                 "api_key" => "aak_replacement",
                 "stream_service_app_id" => app.id
               })
    end

    test "decrypt_api_key/1 round-trips the pasted secret" do
      app = app_fixture()
      key = api_key_fixture(app, %{"api_key" => "aak_round_trip"})

      assert {:ok, "aak_round_trip"} = StreamService.decrypt_api_key(key)
    end

    test "change_api_key/2 returns a changeset" do
      assert %Ecto.Changeset{data: %StreamServiceAppApiKey{}} =
               StreamService.change_api_key(%StreamServiceAppApiKey{})
    end
  end

  describe "self flag" do
    test "create_app/1 creates the app with self false" do
      app = app_fixture()

      assert app.self == false
    end

    test "mark_app_self/1 marks the app and increments lock_version" do
      app = app_fixture()

      assert {:ok, %StreamServiceApp{} = marked} = StreamService.mark_app_self(app.id)

      assert marked.self == true
      assert marked.lock_version == app.lock_version + 1
    end

    test "mark_app_self/1 is idempotent on the self app" do
      app = app_fixture()
      assert {:ok, marked} = StreamService.mark_app_self(app)

      assert {:ok, %StreamServiceApp{self: true}} = StreamService.mark_app_self(marked)
    end

    test "mark_app_self/1 fails when another app is already self" do
      app = app_fixture()
      other = app_fixture()
      assert {:ok, _} = StreamService.mark_app_self(app)

      assert {:error, changeset} = StreamService.mark_app_self(other)

      assert %{self: ["only one app can be marked as self"]} = errors_on(changeset)
      assert StreamService.get_app!(other.id).self == false
    end

    test "unmark_app_self/1 frees the flag for another app" do
      app = app_fixture()
      other = app_fixture()

      assert {:ok, marked} = StreamService.mark_app_self(app)
      assert {:ok, %StreamServiceApp{self: false}} = StreamService.unmark_app_self(marked)

      assert {:ok, %StreamServiceApp{self: true}} = StreamService.mark_app_self(other)
    end

    test "a disabled self app still holds the flag" do
      app = app_fixture()
      other = app_fixture()

      assert {:ok, %StreamServiceApp{self: true, enabled: false}} =
               StreamService.mark_app_self(app)

      assert {:error, changeset} = StreamService.mark_app_self(other)

      assert %{self: ["only one app can be marked as self"]} = errors_on(changeset)
      assert StreamService.get_app!(other.id).self == false
    end

    test "mark_app_self/1 fails with a lock_version error on a stale copy" do
      app = app_fixture()
      assert {:ok, _} = StreamService.rename_app(app.id, "first write")

      assert {:error, changeset} = StreamService.mark_app_self(app)
      assert %{lock_version: [_ | _]} = errors_on(changeset)
    end
  end

  describe "self_credential/0" do
    test "returns the self app's host and decrypted enabled key secret" do
      app = app_fixture(%{"host" => "https://self.example.com"})
      _key = api_key_fixture(app, %{"api_key" => "aak_self_secret"})
      assert {:ok, app} = StreamService.mark_app_self(app)
      assert {:ok, _} = StreamService.enable_app(app)

      assert {:ok, "https://self.example.com", "aak_self_secret"} =
               StreamService.self_credential()
    end

    test "returns {:error, :no_self_app} when no app is marked self" do
      app = app_fixture()
      api_key_fixture(app)

      assert {:error, :no_self_app} = StreamService.self_credential()
    end

    test "returns {:error, :no_self_app} when the self app is disabled" do
      app = app_fixture()
      api_key_fixture(app)
      assert {:ok, _marked} = StreamService.mark_app_self(app)

      assert {:error, :no_self_app} = StreamService.self_credential()
    end

    test "returns {:error, :no_enabled_api_key} when the self app has no enabled key" do
      app = app_fixture()
      _disabled = api_key_fixture(app, %{"enabled" => false})
      assert {:ok, app} = StreamService.mark_app_self(app)
      assert {:ok, _} = StreamService.enable_app(app)

      assert {:error, :no_enabled_api_key} = StreamService.self_credential()
    end
  end
end
