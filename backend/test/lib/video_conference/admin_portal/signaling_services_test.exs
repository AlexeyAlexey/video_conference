defmodule VideoConference.AdminPortal.SignalingServicesTest do
  use VideoConference.DataCase, async: false

  alias VideoConference.AdminPortal.SignalingServices
  alias VideoConference.AdminPortal.SignalingServices.KeyEncryption
  alias VideoConference.AdminPortal.SignalingServices.SignalingServiceApp
  alias VideoConference.AdminPortal.SignalingServices.SignalingServiceAppApiKey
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

  describe "api keys" do
    test "create_api_key/1 stores the secret encrypted" do
      app = app_fixture()

      assert {:ok, %SignalingServiceAppApiKey{} = key} =
               SignalingServices.create_api_key(%{
                 "name" => "prod",
                 "api_key" => "saak_plaintext_secret",
                 "signaling_service_app_id" => app.id
               })

      assert key.api_key != "saak_plaintext_secret"
      assert key.api_key != nil
      assert {:ok, "saak_plaintext_secret"} = KeyEncryption.decrypt(key.api_key)
    end

    test "create_api_key/1 requires name, api_key, and app id" do
      assert {:error, changeset} = SignalingServices.create_api_key(%{})

      errors = errors_on(changeset)
      assert errors.name == ["can't be blank"]
      assert errors.api_key == ["can't be blank"]
      assert errors.signaling_service_app_id == ["can't be blank"]
    end

    test "list_api_keys/1 returns only the app's live keys" do
      app = app_fixture()
      other_app = app_fixture()
      key = api_key_fixture(app, %{"name" => "mine"})
      _other = api_key_fixture(other_app)
      deleted = api_key_fixture(app, %{"name" => "gone", "enabled" => false})
      {:ok, _} = SignalingServices.delete_api_key(deleted)

      assert [%SignalingServiceAppApiKey{id: id}] = SignalingServices.list_api_keys(app.id)
      assert id == key.id
    end

    test "get_api_key!/1 raises for a deleted key" do
      app = app_fixture()
      key = api_key_fixture(app)
      {:ok, _} = SignalingServices.delete_api_key(key)

      assert_raise Ecto.NoResultsError, fn -> SignalingServices.get_api_key!(key.id) end
    end

    test "rename_api_key/2 renames without touching the secret" do
      app = app_fixture()
      key = api_key_fixture(app, %{"api_key" => "saak_unchanged"})

      assert {:ok, %SignalingServiceAppApiKey{} = renamed} =
               SignalingServices.rename_api_key(key, "renamed")

      assert renamed.name == "renamed"
      assert renamed.api_key == key.api_key
      assert renamed.lock_version == key.lock_version + 1
    end

    test "rename_api_key/2 fails on a stale copy" do
      app = app_fixture()
      key = api_key_fixture(app)
      assert {:ok, _} = SignalingServices.rename_api_key(key, "first")

      assert {:error, changeset} = SignalingServices.rename_api_key(key, "second")
      assert %{lock_version: [_ | _]} = errors_on(changeset)
    end

    test "delete_api_key/1 soft-deletes and wipes the secret" do
      app = app_fixture()
      key = api_key_fixture(app)

      assert {:ok, %SignalingServiceAppApiKey{} = deleted} =
               SignalingServices.delete_api_key(key)

      assert deleted.deleted_at != nil

      row = Repo.get(SignalingServiceAppApiKey, key.id)
      assert row.deleted_at != nil
      assert row.api_key == nil
    end

    test "create_api_key/1 defaults enabled to true" do
      app = app_fixture()

      assert {:ok, %SignalingServiceAppApiKey{enabled: true}} =
               SignalingServices.create_api_key(%{
                 "name" => "prod",
                 "api_key" => "saak_secret",
                 "signaling_service_app_id" => app.id
               })
    end

    test "create_api_key/1 allows only one enabled key per app" do
      app = app_fixture()
      _enabled = api_key_fixture(app, %{"enabled" => true})

      assert {:error, changeset} =
               SignalingServices.create_api_key(%{
                 "name" => "second",
                 "api_key" => "saak_second",
                 "enabled" => true,
                 "signaling_service_app_id" => app.id
               })

      assert %{enabled: ["only one enabled API key per app is allowed"]} =
               errors_on(changeset)

      assert {:ok, %SignalingServiceAppApiKey{enabled: false}} =
               SignalingServices.create_api_key(%{
                 "name" => "second",
                 "api_key" => "saak_second",
                 "enabled" => false,
                 "signaling_service_app_id" => app.id
               })
    end

    test "enable_api_key/1 enables a key and increments lock_version" do
      app = app_fixture()
      key = api_key_fixture(app, %{"enabled" => false})

      assert {:ok, %SignalingServiceAppApiKey{} = enabled} =
               SignalingServices.enable_api_key(key)

      assert enabled.enabled == true
      assert enabled.lock_version == key.lock_version + 1
    end

    test "enable_api_key/1 fails when another key is already enabled" do
      app = app_fixture()
      _enabled = api_key_fixture(app, %{"enabled" => true})
      disabled = api_key_fixture(app, %{"enabled" => false})

      assert {:error, changeset} = SignalingServices.enable_api_key(disabled)

      assert %{enabled: ["only one enabled API key per app is allowed"]} =
               errors_on(changeset)

      assert SignalingServices.get_api_key!(disabled.id).enabled == false
    end

    test "enable_api_key/1 fails with a lock_version error on a stale copy" do
      app = app_fixture()
      key = api_key_fixture(app, %{"enabled" => false})
      assert {:ok, _} = SignalingServices.rename_api_key(key, "first write")

      assert {:error, changeset} = SignalingServices.enable_api_key(key)
      assert %{lock_version: [_ | _]} = errors_on(changeset)
    end

    test "disable_api_key/1 disables a key" do
      app = app_fixture()
      key = api_key_fixture(app, %{"enabled" => true})

      assert {:ok, %SignalingServiceAppApiKey{enabled: false}} =
               SignalingServices.disable_api_key(key.id)
    end

    test "a deleted key frees the enabled slot" do
      app = app_fixture()
      key = api_key_fixture(app, %{"enabled" => true})
      {:ok, _} = SignalingServices.delete_api_key(key)

      assert {:ok, %SignalingServiceAppApiKey{enabled: true}} =
               SignalingServices.create_api_key(%{
                 "name" => "replacement",
                 "api_key" => "saak_replacement",
                 "signaling_service_app_id" => app.id
               })
    end

    test "decrypt_api_key/1 round-trips the pasted secret" do
      app = app_fixture()
      key = api_key_fixture(app, %{"api_key" => "saak_round_trip"})

      assert {:ok, "saak_round_trip"} = SignalingServices.decrypt_api_key(key)
    end

    test "change_api_key/2 returns a changeset" do
      assert %Ecto.Changeset{data: %SignalingServiceAppApiKey{}} =
               SignalingServices.change_api_key(%SignalingServiceAppApiKey{})
    end
  end

  describe "has_enabled_api_key?/1" do
    test "returns true for an enabled app holding an enabled key" do
      app = enabled_app_fixture()
      api_key_fixture(app)

      assert SignalingServices.has_enabled_api_key?(app.id) == true
    end

    test "returns false when the app is disabled" do
      app = app_fixture()
      api_key_fixture(app)

      assert SignalingServices.has_enabled_api_key?(app.id) == false
    end

    test "returns false when the key is disabled" do
      app = enabled_app_fixture()
      api_key_fixture(app, %{"enabled" => false})

      assert SignalingServices.has_enabled_api_key?(app.id) == false
    end
  end

  describe "self_credential/1" do
    test "returns the channel's self app host and decrypted enabled key secret" do
      app = app_fixture(%{"host" => "https://self.example.com"})
      _key = api_key_fixture(app, %{"api_key" => "saak_self_secret"})
      assert {:ok, app} = SignalingServices.mark_app_self(app)
      assert {:ok, _} = SignalingServices.enable_app(app)

      assert {:ok, "https://self.example.com", "saak_self_secret"} =
               SignalingServices.self_credential("shared_link_conference")
    end

    test "returns {:error, :no_self_app} when no app on the channel is marked self" do
      app = app_fixture(%{"channel_name" => "phone_call"})
      api_key_fixture(app)
      assert {:ok, app} = SignalingServices.mark_app_self(app)
      assert {:ok, _} = SignalingServices.enable_app(app)

      assert {:error, :no_self_app} =
               SignalingServices.self_credential("shared_link_conference")
    end

    test "returns {:error, :no_self_app} when the channel's self app is disabled" do
      app = app_fixture(%{"channel_name" => "phone_call"})
      api_key_fixture(app)
      assert {:ok, _marked} = SignalingServices.mark_app_self(app)

      assert {:error, :no_self_app} = SignalingServices.self_credential("phone_call")
    end

    test "returns {:error, :no_enabled_api_key} when the self app has no enabled key" do
      app = app_fixture(%{"channel_name" => "phone_call"})
      _disabled = api_key_fixture(app, %{"enabled" => false})
      assert {:ok, app} = SignalingServices.mark_app_self(app)
      assert {:ok, _} = SignalingServices.enable_app(app)

      assert {:error, :no_enabled_api_key} =
               SignalingServices.self_credential("phone_call")
    end

    test "returns {:error, :no_enabled_api_key} when the self app has no key" do
      app = app_fixture(%{"channel_name" => "phone_call"})
      assert {:ok, app} = SignalingServices.mark_app_self(app)
      assert {:ok, _} = SignalingServices.enable_app(app)

      assert {:error, :no_enabled_api_key} =
               SignalingServices.self_credential("phone_call")
    end
  end
end
