defmodule VideoConference.AdminPortal.StreamServiceTest do
  use VideoConference.DataCase, async: false

  alias VideoConference.AdminPortal.StreamService
  alias VideoConference.AdminPortal.StreamService.StreamServiceApp
  alias VideoConference.AdminPortal.StreamService.StreamServiceAppApiKey
  alias VideoConference.AdminPortal.StreamService.StreamServiceSigningKey
  alias VideoConference.AdminPortal.StreamService.KeyEncryption

  import VideoConference.StreamServiceFixtures

  describe "list_apps/1" do
    test "returns all non-deleted apps ordered by name" do
      app_fixture(%{"name" => "zzz"})
      app_fixture(%{"name" => "aaa"})
      deleted = app_fixture(%{"name" => "deleted"})
      {:ok, _} = StreamService.delete_app(deleted)

      apps = StreamService.list_apps()

      assert [%StreamServiceApp{name: "aaa"}, %StreamServiceApp{name: "zzz"}] = apps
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

    test "raises for a deleted app" do
      app = app_fixture()
      {:ok, _} = StreamService.delete_app(app)

      assert_raise Ecto.NoResultsError, fn -> StreamService.get_app!(app.id) end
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
      assert app.deleted_at == nil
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

    test "reuses a deleted app's name" do
      app = app_fixture(%{"name" => "recycled"})
      {:ok, _} = StreamService.delete_app(app)

      assert {:ok, %StreamServiceApp{name: "recycled"}} =
               StreamService.create_app(%{
                 "id" => Ecto.UUID.generate(),
                 "name" => "recycled",
                 "host" => "https://stream.example.com"
               })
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

  describe "delete_app/1" do
    test "soft-deletes the app" do
      app = app_fixture()

      assert {:ok, %StreamServiceApp{} = deleted} = StreamService.delete_app(app)

      assert deleted.deleted_at != nil

      row = Repo.get(StreamServiceApp, app.id)
      assert row.deleted_at != nil
    end

    test "cascades: soft-deletes keys and wipes their secrets" do
      app = app_fixture()
      key1 = api_key_fixture(app)
      key2 = api_key_fixture(app, %{"enabled" => false})

      assert {:ok, _app} = StreamService.delete_app(app)

      for key <- [key1, key2] do
        row = Repo.get(StreamServiceAppApiKey, key.id)
        assert row.deleted_at != nil
        assert row.api_key == nil
      end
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

  describe "signing keys" do
    test "create_signing_key/1 stores the private key encrypted" do
      app = app_fixture()

      assert {:ok, %StreamServiceSigningKey{} = key} =
               StreamService.create_signing_key(%{
                 "name" => "prod",
                 "key_id" => Ecto.UUID.generate(),
                 "public_key" => "-----BEGIN PUBLIC KEY-----\npub\n-----END PUBLIC KEY-----",
                 "private_key" => "-----BEGIN PRIVATE KEY-----\npriv\n-----END PRIVATE KEY-----",
                 "stream_service_app_id" => app.id
               })

      assert key.private_key != "-----BEGIN PRIVATE KEY-----\npriv\n-----END PRIVATE KEY-----"
      assert key.private_key != nil

      assert {:ok, "-----BEGIN PRIVATE KEY-----\npriv\n-----END PRIVATE KEY-----"} =
               KeyEncryption.decrypt(key.private_key)
    end

    test "create_signing_key/1 requires name, keys, and app id" do
      assert {:error, changeset} = StreamService.create_signing_key(%{})

      errors = errors_on(changeset)
      assert errors.name == ["can't be blank"]
      assert errors.public_key == ["can't be blank"]
      assert errors.private_key == ["can't be blank"]
      assert errors.stream_service_app_id == ["can't be blank"]
    end

    test "create_signing_key/1 defaults algorithm to RS256" do
      app = app_fixture()

      assert {:ok, %StreamServiceSigningKey{algorithm: "RS256"}} =
               StreamService.create_signing_key(%{
                 "name" => "noalg",
                 "public_key" => "pub",
                 "private_key" => "priv",
                 "stream_service_app_id" => app.id
               })
    end

    test "create_signing_key/1 rejects an unsupported algorithm" do
      app = app_fixture()

      assert {:error, changeset} =
               StreamService.create_signing_key(%{
                 "name" => "badalg",
                 "algorithm" => "HS256",
                 "public_key" => "pub",
                 "private_key" => "priv",
                 "stream_service_app_id" => app.id
               })

      assert %{algorithm: [_ | _]} = errors_on(changeset)
    end

    test "create_signing_key/1 is created disabled when key_id is blank" do
      app = app_fixture()

      assert {:ok, %StreamServiceSigningKey{key_id: nil, enabled: false}} =
               StreamService.create_signing_key(%{
                 "name" => "nokid",
                 "public_key" => "pub",
                 "private_key" => "priv",
                 "enabled" => true,
                 "stream_service_app_id" => app.id
               })
    end

    test "create_signing_key/1 keeps enabled when key_id is present" do
      app = app_fixture()
      key = signing_key_fixture(app, %{"enabled" => true})

      assert key.enabled == true
      assert key.key_id != nil
    end

    test "list_signing_keys/1 returns only the app's live keys" do
      app = app_fixture()
      other_app = app_fixture()
      key = signing_key_fixture(app, %{"name" => "mine"})
      _other = signing_key_fixture(other_app)
      deleted = signing_key_fixture(app, %{"name" => "gone"})
      {:ok, _} = StreamService.delete_signing_key(deleted)

      assert [%StreamServiceSigningKey{id: id}] = StreamService.list_signing_keys(app.id)
      assert id == key.id
    end

    test "get_signing_key!/1 raises for a deleted key" do
      app = app_fixture()
      key = signing_key_fixture(app)
      {:ok, _} = StreamService.delete_signing_key(key)

      assert_raise Ecto.NoResultsError, fn -> StreamService.get_signing_key!(key.id) end
    end

    test "rename_signing_key/2 renames without touching other fields" do
      app = app_fixture()
      key = signing_key_fixture(app)

      assert {:ok, %StreamServiceSigningKey{} = renamed} =
               StreamService.rename_signing_key(key, "renamed")

      assert renamed.name == "renamed"
      assert renamed.private_key == key.private_key
      assert renamed.public_key == key.public_key
      assert renamed.algorithm == key.algorithm
      assert renamed.key_id == key.key_id
      assert renamed.lock_version == key.lock_version + 1
    end

    test "rename_signing_key/2 fails on a stale copy" do
      app = app_fixture()
      key = signing_key_fixture(app)
      assert {:ok, _} = StreamService.rename_signing_key(key, "first")

      assert {:error, changeset} = StreamService.rename_signing_key(key, "second")
      assert %{lock_version: [_ | _]} = errors_on(changeset)
    end

    test "edit_signing_key_id/2 changes only key_id" do
      app = app_fixture()
      key = signing_key_fixture(app, %{"enabled" => false, "key_id" => nil})
      new_key_id = Ecto.UUID.generate()

      assert {:ok, %StreamServiceSigningKey{} = updated} =
               StreamService.edit_signing_key_id(key, new_key_id)

      assert updated.key_id == new_key_id
      assert updated.name == key.name
      assert updated.private_key == key.private_key
      assert updated.stream_service_app_id == key.stream_service_app_id
    end

    test "edit_signing_key_id/2 clearing key_id disables an enabled key" do
      app = app_fixture()
      key = signing_key_fixture(app, %{"enabled" => true})

      assert {:ok, %StreamServiceSigningKey{key_id: nil, enabled: false}} =
               StreamService.edit_signing_key_id(key, "")
    end

    test "enable_signing_key/1 enables a key with key_id" do
      app = app_fixture()
      key = signing_key_fixture(app, %{"enabled" => false})

      assert {:ok, %StreamServiceSigningKey{enabled: true} = enabled} =
               StreamService.enable_signing_key(key)

      assert enabled.lock_version == key.lock_version + 1
    end

    test "enable_signing_key/1 fails when key_id is blank" do
      app = app_fixture()
      key = signing_key_fixture(app, %{"enabled" => false, "key_id" => nil})

      assert {:error, changeset} = StreamService.enable_signing_key(key)
      assert %{key_id: [_ | _]} = errors_on(changeset)
      assert StreamService.get_signing_key!(key.id).enabled == false
    end

    test "disable_signing_key/1 disables a key" do
      app = app_fixture()
      key = signing_key_fixture(app, %{"enabled" => true})

      assert {:ok, %StreamServiceSigningKey{enabled: false}} =
               StreamService.disable_signing_key(key.id)
    end

    test "delete_signing_key/1 soft-deletes and wipes the private key" do
      app = app_fixture()
      key = signing_key_fixture(app)

      assert {:ok, %StreamServiceSigningKey{} = deleted} =
               StreamService.delete_signing_key(key)

      assert deleted.deleted_at != nil

      row = Repo.get(StreamServiceSigningKey, key.id)
      assert row.deleted_at != nil
      assert row.private_key == nil
    end

    test "change_signing_key/2 returns a changeset" do
      assert %Ecto.Changeset{data: %StreamServiceSigningKey{}} =
               StreamService.change_signing_key(%StreamServiceSigningKey{})
    end

    test "generate_key_pair/1 round-trips PEMs for every supported algorithm" do
      for algorithm <- StreamServiceSigningKey.supported_algorithms() do
        {public_pem, private_pem} = StreamService.generate_key_pair(algorithm)

        assert public_pem =~ "-----BEGIN"
        assert private_pem =~ "-----BEGIN"
        refute public_pem == private_pem

        public_jwk = JOSE.JWK.from_pem(public_pem)
        private_jwk = JOSE.JWK.from_pem(private_pem)
        assert %JOSE.JWK{} = public_jwk
        assert %JOSE.JWK{} = private_jwk

        {_jwk, derived_public_pem} =
          JOSE.JWK.to_pem(JOSE.JWK.to_public(private_jwk))

        assert derived_public_pem == public_pem
      end
    end

    test "generate_signing_key/1 stores encrypted private key and returns public PEM" do
      app = app_fixture()

      assert {:ok, %StreamServiceSigningKey{} = key, public_pem} =
               StreamService.generate_signing_key(%{
                 "name" => "generated",
                 "algorithm" => "ES256",
                 "key_id" => Ecto.UUID.generate(),
                 "stream_service_app_id" => app.id
               })

      assert public_pem =~ "-----BEGIN"
      assert key.public_key == public_pem
      assert key.private_key != nil
      assert {:ok, private_pem} = KeyEncryption.decrypt(key.private_key)
      assert private_pem =~ "-----BEGIN"
    end

    test "generate_signing_key/1 rejects an unsupported algorithm" do
      app = app_fixture()

      assert {:error, changeset} =
               StreamService.generate_signing_key(%{
                 "name" => "badalg",
                 "algorithm" => "HS256",
                 "stream_service_app_id" => app.id
               })

      assert %{algorithm: [_ | _]} = errors_on(changeset)
    end

    test "delete_app/1 cascades to signing keys and wipes private_key" do
      app = app_fixture()
      key = signing_key_fixture(app)
      disabled = signing_key_fixture(app, %{"enabled" => false, "key_id" => nil})

      assert {:ok, _app} = StreamService.delete_app(app)

      for k <- [key, disabled] do
        row = Repo.get(StreamServiceSigningKey, k.id)
        assert row.deleted_at != nil
        assert row.private_key == nil
      end
    end
  end
end
