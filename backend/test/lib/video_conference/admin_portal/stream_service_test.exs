defmodule VideoConference.AdminPortal.StreamServiceTest do
  use VideoConference.DataCase, async: false

  import Plug.Conn

  alias VideoConference.AdminPortal.StreamService
  alias VideoConference.AdminPortal.StreamService.StreamServiceApp
  alias VideoConference.AdminPortal.StreamService.StreamServiceAppApiKey
  alias VideoConference.AdminPortal.StreamService.StreamServiceSigningKey
  alias VideoConference.AdminPortal.StreamService.KeyEncryption

  import VideoConference.StreamServiceFixtures, except: [stub_remote: 1]

  defp stub_remote(plug) do
    Application.put_env(:video_conference, :stream_service_rest_api, plug: plug)

    on_exit(fn ->
      Application.delete_env(:video_conference, :stream_service_rest_api)
    end)
  end

  defp echo_remote(conn, status \\ 200, body \\ ~s|{"key_id":"remote-key-id"}|) do
    {:ok, raw_body, conn} = read_body(conn)

    send(
      self(),
      {:remote_request,
       %{
         method: conn.method,
         request_path: conn.request_path,
         query_string: conn.query_string,
         x_api_key: get_req_header(conn, "x-api-key"),
         body: if(raw_body == "", do: nil, else: Jason.decode!(raw_body))
       }}
    )

    conn
    |> put_resp_content_type("application/json")
    |> send_resp(status, body)
  end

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

  describe "has_enabled_api_key?/1" do
    test "returns true for an enabled app holding an enabled key" do
      app = enabled_app_fixture()
      api_key_fixture(app)

      assert StreamService.has_enabled_api_key?(app.id) == true
    end

    test "returns false when the app is disabled" do
      app = app_fixture()
      api_key_fixture(app)

      assert StreamService.has_enabled_api_key?(app.id) == false
    end

    test "returns false when the key is disabled" do
      app = enabled_app_fixture()
      api_key_fixture(app, %{"enabled" => false})

      assert StreamService.has_enabled_api_key?(app.id) == false
    end
  end

  describe "signing keys" do
    test "create_signing_key/1 stores the private key encrypted" do
      app = app_fixture()

      assert {:ok, %StreamServiceSigningKey{} = key} =
               StreamService.create_signing_key(%{
                 "name" => "prod",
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

    test "create_signing_key/1 with a key_id checks the remote record first" do
      app = enabled_app_fixture()
      api_key_fixture(app)
      key_id = Ecto.UUID.generate()
      public_pem = "-----BEGIN PUBLIC KEY-----\npub\n-----END PUBLIC KEY-----"

      stub_remote(fn conn ->
        echo_remote(
          conn,
          200,
          Jason.encode!(%{
            "key" => public_pem,
            "enabled" => false,
            "algorithm" => "RS256"
          })
        )
      end)

      assert {:ok, %StreamServiceSigningKey{key_id: ^key_id, enabled: false}} =
               StreamService.create_signing_key(%{
                 "name" => "bound",
                 "key_id" => key_id,
                 "algorithm" => "RS256",
                 "public_key" => public_pem,
                 "private_key" => "priv",
                 "enabled" => false,
                 "stream_service_app_id" => app.id
               })

      assert_received {:remote_request, request}
      assert request.method == "GET"
      assert request.request_path =~ "/public-keys/get"
      assert request.query_string == "key_id=#{key_id}"
    end

    test "create_signing_key/1 with a key_id aborts when remote values mismatch" do
      app = enabled_app_fixture()
      api_key_fixture(app)
      public_pem = "-----BEGIN PUBLIC KEY-----\npub\n-----END PUBLIC KEY-----"

      stub_remote(fn conn ->
        echo_remote(
          conn,
          200,
          Jason.encode!(%{
            "key" => public_pem,
            "enabled" => true,
            "algorithm" => "EdDSA"
          })
        )
      end)

      assert {:error, {:remote_mismatch, :algorithm, "RS256", "EdDSA"}} =
               StreamService.create_signing_key(%{
                 "name" => "bound",
                 "key_id" => Ecto.UUID.generate(),
                 "algorithm" => "RS256",
                 "public_key" => public_pem,
                 "private_key" => "priv",
                 "enabled" => true,
                 "stream_service_app_id" => app.id
               })

      assert StreamService.list_signing_keys(app.id) == []
    end

    test "create_signing_key/1 with a key_id aborts when the remote record is missing" do
      app = enabled_app_fixture()
      api_key_fixture(app)

      stub_remote(fn conn -> echo_remote(conn, 404, ~s|{"errors":{"detail":"Not Found"}}|) end)

      assert {:error, 404, _body} =
               StreamService.create_signing_key(%{
                 "name" => "bound",
                 "key_id" => Ecto.UUID.generate(),
                 "algorithm" => "RS256",
                 "public_key" => "pub",
                 "private_key" => "priv",
                 "stream_service_app_id" => app.id
               })

      assert StreamService.list_signing_keys(app.id) == []
    end

    test "create_signing_key/1 rejects a key_id already taken in the app" do
      app = enabled_app_fixture()
      api_key_fixture(app)
      taken = signing_key_fixture(app)
      public_pem = "-----BEGIN PUBLIC KEY-----\npub\n-----END PUBLIC KEY-----"

      stub_remote(fn conn ->
        echo_remote(
          conn,
          200,
          Jason.encode!(%{
            "key" => public_pem,
            "enabled" => true,
            "algorithm" => "RS256"
          })
        )
      end)

      assert {:error, changeset} =
               StreamService.create_signing_key(%{
                 "name" => "dup",
                 "key_id" => taken.key_id,
                 "algorithm" => "RS256",
                 "public_key" => public_pem,
                 "private_key" => "priv",
                 "enabled" => true,
                 "stream_service_app_id" => app.id
               })

      assert %{key_id: ["has already been taken"]} = errors_on(changeset)
    end

    test "create_signing_key/1 with a non-UUID key_id is rejected locally" do
      app = app_fixture()

      assert {:error, changeset} =
               StreamService.create_signing_key(%{
                 "name" => "bound",
                 "key_id" => "asdasdasd",
                 "algorithm" => "RS256",
                 "public_key" => "pub",
                 "private_key" => "priv",
                 "stream_service_app_id" => app.id
               })

      assert %{key_id: ["must be a valid UUID"]} = errors_on(changeset)
      assert StreamService.list_signing_keys(app.id) == []
      refute_received {:remote_request, _request}
    end

    test "create_signing_key/1 with a key_id aborts without an enabled api key" do
      app = app_fixture()

      assert {:error, :no_enabled_api_key} =
               StreamService.create_signing_key(%{
                 "name" => "bound",
                 "key_id" => Ecto.UUID.generate(),
                 "algorithm" => "RS256",
                 "public_key" => "pub",
                 "private_key" => "priv",
                 "stream_service_app_id" => app.id
               })

      assert StreamService.list_signing_keys(app.id) == []
      refute_received {:remote_request, _request}
    end

    test "create_signing_key/1 without a key_id makes no remote call" do
      app = app_fixture()

      assert {:ok, %StreamServiceSigningKey{}} =
               StreamService.create_signing_key(%{
                 "name" => "unbound",
                 "public_key" => "pub",
                 "private_key" => "priv",
                 "stream_service_app_id" => app.id
               })

      refute_received {:remote_request, _request}
    end

    test "list_signing_keys/1 returns only the app's live keys" do
      app = enabled_app_fixture()
      other_app = app_fixture()
      key = signing_key_fixture(app, %{"name" => "mine"})
      _other = signing_key_fixture(other_app)
      deleted = signing_key_fixture(app, %{"name" => "gone"})
      api_key_fixture(app)

      stub_remote(&echo_remote/1)

      {:ok, _} = StreamService.delete_signing_key(deleted)

      assert [%StreamServiceSigningKey{id: id}] = StreamService.list_signing_keys(app.id)
      assert id == key.id
    end

    test "get_signing_key!/1 raises for a deleted key" do
      app = enabled_app_fixture()
      api_key_fixture(app)
      key = signing_key_fixture(app)

      stub_remote(&echo_remote/1)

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

    test "edit_signing_key_id/2 rejects a non-UUID key_id" do
      app = app_fixture()
      key = signing_key_fixture(app, %{"enabled" => false, "key_id" => nil})

      assert {:error, changeset} = StreamService.edit_signing_key_id(key, "asdasdasd")
      assert %{key_id: ["must be a valid UUID"]} = errors_on(changeset)
      assert StreamService.get_signing_key!(key.id).key_id == nil
    end

    test "edit_signing_key_id/2 rejects a key_id already taken in the app" do
      app = app_fixture()
      taken = signing_key_fixture(app)
      key = signing_key_fixture(app, %{"enabled" => false, "key_id" => nil})

      assert {:error, changeset} = StreamService.edit_signing_key_id(key, taken.key_id)
      assert %{key_id: ["has already been taken"]} = errors_on(changeset)
      assert StreamService.get_signing_key!(key.id).key_id == nil
    end

    test "edit_signing_key_id/2 rejects a published key" do
      app = app_fixture()
      key = signing_key_fixture(app, %{"enabled" => true})

      assert {:error, :already_published} = StreamService.edit_signing_key_id(key, "")

      assert {:error, :already_published} =
               StreamService.edit_signing_key_id(key, Ecto.UUID.generate())
    end

    test "enable_signing_key/1 enables a key with key_id" do
      app = enabled_app_fixture()
      api_key_fixture(app)
      key = signing_key_fixture(app, %{"enabled" => false})

      stub_remote(&echo_remote/1)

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
      app = enabled_app_fixture()
      api_key_fixture(app)
      key = signing_key_fixture(app, %{"enabled" => true})

      stub_remote(&echo_remote/1)

      assert {:ok, %StreamServiceSigningKey{enabled: false}} =
               StreamService.disable_signing_key(key.id)
    end

    test "delete_signing_key/1 soft-deletes and wipes the private key" do
      app = enabled_app_fixture()
      api_key_fixture(app)
      key = signing_key_fixture(app)

      stub_remote(&echo_remote/1)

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
                 "stream_service_app_id" => app.id
               })

      assert public_pem =~ "-----BEGIN"
      assert key.public_key == public_pem
      assert key.private_key != nil
      assert {:ok, private_pem} = KeyEncryption.decrypt(key.private_key)
      assert private_pem =~ "-----BEGIN"
    end

    test "generate_signing_key/1 with a key_id checks the remote record first" do
      app = enabled_app_fixture()
      api_key_fixture(app)

      stub_remote(fn conn ->
        echo_remote(
          conn,
          200,
          Jason.encode!(%{
            "key" => "different public key",
            "enabled" => true,
            "algorithm" => "ES256"
          })
        )
      end)

      assert {:error, {:remote_mismatch, :public_key}} =
               StreamService.generate_signing_key(%{
                 "name" => "generated",
                 "algorithm" => "ES256",
                 "key_id" => Ecto.UUID.generate(),
                 "stream_service_app_id" => app.id
               })

      assert StreamService.list_signing_keys(app.id) == []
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

    test "signing keys are not touched when an app is disabled" do
      app = app_fixture()
      key = signing_key_fixture(app)

      assert {:ok, _app} = StreamService.disable_app(app)

      row = Repo.get(StreamServiceSigningKey, key.id)
      assert row.deleted_at == nil
      assert row.private_key == key.private_key
    end
  end

  describe "publish_signing_key/2" do
    test "publishes the public key and stores the returned key_id" do
      app = enabled_app_fixture()
      api_key_fixture(app, %{"api_key" => "aak_publish_secret"})

      key =
        signing_key_fixture(app, %{
          "key_id" => nil,
          "enabled" => false,
          "name" => "prod key"
        })

      remote_key_id = Ecto.UUID.generate()

      stub_remote(fn conn -> echo_remote(conn, 200, Jason.encode!(%{key_id: remote_key_id})) end)

      assert {:ok, %StreamServiceSigningKey{} = published} =
               StreamService.publish_signing_key(app, key)

      assert published.key_id == remote_key_id
      assert StreamService.get_signing_key!(key.id).key_id == remote_key_id

      assert_received {:remote_request, request}
      assert request.method == "POST"

      assert request.request_path ==
               "/stream-server-admin/api/application/public-keys/add"

      assert request.x_api_key == ["aak_publish_secret"]

      assert request.body == %{
               "public_key" => key.public_key,
               "algorithm" => key.algorithm,
               "enabled" => false,
               "name" => "prod key",
               "external_id" => key.id
             }
    end

    test "carries no private key material in the request" do
      app = enabled_app_fixture()
      api_key_fixture(app)

      key =
        signing_key_fixture(app, %{
          "key_id" => nil,
          "enabled" => false,
          "private_key" => "-----BEGIN PRIVATE KEY-----\nsecretpriv\n-----END PRIVATE KEY-----"
        })

      stub_remote(fn conn ->
        echo_remote(conn, 200, Jason.encode!(%{key_id: Ecto.UUID.generate()}))
      end)

      assert {:ok, _key} = StreamService.publish_signing_key(app, key)

      assert_received {:remote_request, request}
      refute Map.has_key?(request.body, "private_key")

      refute request.body |> Map.values() |> Enum.join() =~ "PRIVATE KEY"
    end

    test "a retry re-sends external_id so the remote returns the same key_id" do
      app = enabled_app_fixture()
      api_key_fixture(app)
      key = signing_key_fixture(app, %{"key_id" => nil, "enabled" => false})
      remote_key_id = Ecto.UUID.generate()

      stub_remote(fn conn -> echo_remote(conn, 200, Jason.encode!(%{key_id: remote_key_id})) end)

      assert {:ok, %{key_id: ^remote_key_id}} = StreamService.publish_signing_key(app, key)

      # A retry holding the stale pre-publish copy hits the remote
      # again; the same external_id lets the remote return the existing
      # key_id instead of creating a duplicate record.
      assert {:error, %Ecto.Changeset{} = changeset} =
               StreamService.publish_signing_key(app, key)

      assert %{lock_version: [_ | _]} = errors_on(changeset)

      assert_received {:remote_request, retry}
      assert retry.body["external_id"] == key.id
    end

    test "an already published key is not re-published" do
      app = app_fixture()
      api_key_fixture(app)
      key = signing_key_fixture(app)

      stub_remote(&echo_remote/1)

      assert {:error, :already_published} = StreamService.publish_signing_key(app, key)
      refute_received {:remote_request, _request}
    end

    test "fails without an enabled API key and leaves the key untouched" do
      app = app_fixture()
      _disabled = api_key_fixture(app, %{"enabled" => false})
      key = signing_key_fixture(app, %{"key_id" => nil, "enabled" => false})

      stub_remote(&echo_remote/1)

      assert {:error, :no_enabled_api_key} = StreamService.publish_signing_key(app, key)

      assert StreamService.get_signing_key!(key.id).key_id == nil
      refute_received {:remote_request, _request}
    end

    test "fails on a disabled app and leaves the key untouched" do
      app = app_fixture()
      api_key_fixture(app)
      key = signing_key_fixture(app, %{"key_id" => nil, "enabled" => false})

      stub_remote(&echo_remote/1)

      assert {:error, :no_enabled_api_key} = StreamService.publish_signing_key(app, key)

      assert StreamService.get_signing_key!(key.id).key_id == nil
      refute_received {:remote_request, _request}
    end

    test "returns the remote error and leaves key_id unset" do
      app = enabled_app_fixture()
      api_key_fixture(app)
      key = signing_key_fixture(app, %{"key_id" => nil, "enabled" => false})

      stub_remote(fn conn -> echo_remote(conn, 401, ~s|{"errors":{"detail":"Unauthorized"}}|) end)

      assert {:error, 401, %{"errors" => _}} = StreamService.publish_signing_key(app, key)
      assert StreamService.get_signing_key!(key.id).key_id == nil
    end
  end

  describe "remote-synchronized enable/disable" do
    test "enabling a published key calls remote enable first" do
      app = enabled_app_fixture()
      api_key_fixture(app, %{"api_key" => "aak_toggle_secret"})
      key = signing_key_fixture(app, %{"enabled" => false})

      stub_remote(fn conn -> echo_remote(conn, 200, Jason.encode!(%{key_id: key.key_id})) end)

      assert {:ok, %StreamServiceSigningKey{enabled: true}} =
               StreamService.enable_signing_key(key)

      assert_received {:remote_request, request}
      assert request.method == "POST"

      assert request.request_path ==
               "/stream-server-admin/api/application/public-keys/enable"

      assert request.x_api_key == ["aak_toggle_secret"]
      assert request.body == %{"key_id" => key.key_id}
      assert StreamService.get_signing_key!(key.id).enabled == true
    end

    test "disabling a published key calls remote disable first" do
      app = enabled_app_fixture()
      api_key_fixture(app)
      key = signing_key_fixture(app, %{"enabled" => true})

      stub_remote(fn conn -> echo_remote(conn, 200, Jason.encode!(%{key_id: key.key_id})) end)

      assert {:ok, %StreamServiceSigningKey{enabled: false}} =
               StreamService.disable_signing_key(key)

      assert_received {:remote_request, request}

      assert request.request_path ==
               "/stream-server-admin/api/application/public-keys/disable"

      assert request.body == %{"key_id" => key.key_id}
      assert StreamService.get_signing_key!(key.id).enabled == false
    end

    test "remote failure leaves enabled and key_id untouched" do
      app = enabled_app_fixture()
      api_key_fixture(app)
      key = signing_key_fixture(app, %{"enabled" => false})

      stub_remote(fn conn -> echo_remote(conn, 500, ~s|{"errors":{"detail":"boom"}}|) end)

      assert {:error, 500, %{"errors" => _}} = StreamService.enable_signing_key(key)

      reloaded = StreamService.get_signing_key!(key.id)
      assert reloaded.enabled == false
      assert reloaded.key_id == key.key_id
    end

    test "a remote 404 leaves enabled and key_id untouched" do
      app = enabled_app_fixture()
      api_key_fixture(app)
      key = signing_key_fixture(app, %{"enabled" => false})

      stub_remote(fn conn -> echo_remote(conn, 404, ~s|{"errors":{"detail":"Not Found"}}|) end)

      assert {:error, 404, _body} = StreamService.enable_signing_key(key)

      reloaded = StreamService.get_signing_key!(key.id)
      assert reloaded.enabled == false
      assert reloaded.key_id == key.key_id
    end

    test "unpublished keys keep local-only behavior" do
      app = app_fixture()
      key = signing_key_fixture(app, %{"enabled" => false, "key_id" => nil})

      stub_remote(&echo_remote/1)

      assert {:error, changeset} = StreamService.enable_signing_key(key)
      assert %{key_id: [_ | _]} = errors_on(changeset)

      assert {:ok, %StreamServiceSigningKey{enabled: false}} =
               StreamService.disable_signing_key(key)

      refute_received {:remote_request, _request}
    end
  end

  describe "remote-synchronized removal" do
    test "removes the remote public key before the local soft-delete" do
      app = enabled_app_fixture()
      api_key_fixture(app, %{"api_key" => "aak_remove_secret"})
      key = signing_key_fixture(app)

      stub_remote(fn conn -> echo_remote(conn, 200, Jason.encode!(%{key_id: key.key_id})) end)

      assert {:ok, %StreamServiceSigningKey{} = deleted} =
               StreamService.delete_signing_key(key)

      assert deleted.deleted_at != nil

      assert_received {:remote_request, request}
      assert request.method == "POST"

      assert request.request_path ==
               "/stream-server-admin/api/application/public-keys/remove"

      assert request.x_api_key == ["aak_remove_secret"]
      assert request.body == %{"key_id" => key.key_id}

      row = Repo.get(StreamServiceSigningKey, key.id)
      assert row.deleted_at != nil
      assert row.private_key == nil
    end

    test "a remote 404 still deletes locally" do
      app = enabled_app_fixture()
      api_key_fixture(app)
      key = signing_key_fixture(app)

      stub_remote(fn conn -> echo_remote(conn, 404, ~s|{"errors":{"detail":"Not Found"}}|) end)

      assert {:ok, %StreamServiceSigningKey{}} = StreamService.delete_signing_key(key)
      assert Repo.get(StreamServiceSigningKey, key.id).deleted_at != nil
    end

    test "a remote failure aborts the delete and keeps the key" do
      app = enabled_app_fixture()
      api_key_fixture(app)
      key = signing_key_fixture(app)

      stub_remote(fn conn -> echo_remote(conn, 500, ~s|{"errors":{"detail":"boom"}}|) end)

      assert {:error, 500, _body} = StreamService.delete_signing_key(key)

      row = Repo.get(StreamServiceSigningKey, key.id)
      assert row.deleted_at == nil
      assert row.private_key != nil
    end

    test "unpublished keys delete locally with no remote call" do
      app = app_fixture()
      key = signing_key_fixture(app, %{"enabled" => false, "key_id" => nil})

      stub_remote(&echo_remote/1)

      assert {:ok, %StreamServiceSigningKey{}} = StreamService.delete_signing_key(key)
      assert Repo.get(StreamServiceSigningKey, key.id).deleted_at != nil
      refute_received {:remote_request, _request}
    end
  end

  describe "set_signing_key_id/2" do
    test "an unchanged key_id returns the key without writing" do
      app = app_fixture()
      key = signing_key_fixture(app)

      stub_remote(&echo_remote/1)

      assert {:ok, %StreamServiceSigningKey{} = updated} =
               StreamService.set_signing_key_id(key, key.key_id)

      assert updated == key
      assert updated.lock_version == key.lock_version

      refute_received {:remote_request, _request}
    end

    test "a non-UUID key_id is rejected without a remote call" do
      app = app_fixture()
      api_key_fixture(app)
      key = signing_key_fixture(app, %{"enabled" => false, "key_id" => nil})

      stub_remote(&echo_remote/1)

      assert {:error, :invalid_key_id} =
               StreamService.set_signing_key_id(key, "asdasdasd")

      assert StreamService.get_signing_key!(key.id).key_id == nil

      refute_received {:remote_request, _request}
    end

    test "a repoint on a published key is rejected" do
      app = app_fixture()
      api_key_fixture(app)
      key = signing_key_fixture(app, %{"enabled" => true})
      new_key_id = Ecto.UUID.generate()

      stub_remote(&echo_remote/1)

      assert {:error, :already_published} =
               StreamService.set_signing_key_id(key, new_key_id)

      assert StreamService.get_signing_key!(key.id).key_id == key.key_id

      refute_received {:remote_request, _request}
    end

    test "a mismatched remote public key aborts" do
      app = enabled_app_fixture()
      api_key_fixture(app)
      key = signing_key_fixture(app, %{"enabled" => false, "key_id" => nil})
      new_key_id = Ecto.UUID.generate()

      stub_remote(fn conn ->
        echo_remote(
          conn,
          200,
          Jason.encode!(%{
            "key" => "other public key",
            "enabled" => false,
            "algorithm" => "RS256"
          })
        )
      end)

      assert {:error, {:remote_mismatch, :public_key}} =
               StreamService.set_signing_key_id(key, new_key_id)

      assert StreamService.get_signing_key!(key.id).key_id == nil
    end

    test "a mismatched remote algorithm aborts" do
      app = enabled_app_fixture()
      api_key_fixture(app)
      key = signing_key_fixture(app, %{"enabled" => false, "key_id" => nil})
      new_key_id = Ecto.UUID.generate()

      stub_remote(fn conn ->
        echo_remote(
          conn,
          200,
          Jason.encode!(%{
            "key" => key.public_key,
            "enabled" => false,
            "algorithm" => "EdDSA"
          })
        )
      end)

      assert {:error, {:remote_mismatch, :algorithm, "RS256", "EdDSA"}} =
               StreamService.set_signing_key_id(key, new_key_id)

      assert StreamService.get_signing_key!(key.id).key_id == nil

      assert_received {:remote_request, status_request}
      assert status_request.request_path =~ "/get"

      refute_received {:remote_request, _request}
    end

    test "a mismatched remote enabled flag aborts" do
      app = enabled_app_fixture()
      api_key_fixture(app)
      key = signing_key_fixture(app, %{"enabled" => false, "key_id" => nil})
      new_key_id = Ecto.UUID.generate()

      stub_remote(fn conn ->
        echo_remote(
          conn,
          200,
          Jason.encode!(%{
            "key" => key.public_key,
            "enabled" => true,
            "algorithm" => "RS256"
          })
        )
      end)

      assert {:error, {:remote_mismatch, :enabled, false, true}} =
               StreamService.set_signing_key_id(key, new_key_id)

      assert StreamService.get_signing_key!(key.id).key_id == nil
    end

    test "clearing a published key_id is rejected" do
      app = app_fixture()
      api_key_fixture(app)
      key = signing_key_fixture(app, %{"enabled" => true})

      stub_remote(&echo_remote/1)

      assert {:error, :already_published} =
               StreamService.set_signing_key_id(key, "")

      assert StreamService.get_signing_key!(key.id).key_id == key.key_id

      refute_received {:remote_request, _request}
    end

    test "setting a key_id on an unpublished key stores it when the remote record matches" do
      app = enabled_app_fixture()
      api_key_fixture(app)
      key = signing_key_fixture(app, %{"enabled" => false, "key_id" => nil})
      new_key_id = Ecto.UUID.generate()

      stub_remote(fn conn ->
        echo_remote(
          conn,
          200,
          Jason.encode!(%{
            # Newlines are ignored when comparing public keys
            "key" => String.replace(key.public_key, "\n", ""),
            "enabled" => false,
            "algorithm" => "RS256"
          })
        )
      end)

      assert {:ok, %StreamServiceSigningKey{} = updated} =
               StreamService.set_signing_key_id(key, new_key_id)

      assert updated.key_id == new_key_id
      assert updated.enabled == false
      assert updated.algorithm == "RS256"

      assert_received {:remote_request, request}
      assert request.method == "GET"

      assert request.request_path ==
               "/stream-server-admin/api/application/public-keys/get"

      refute_received {:remote_request, _request}
    end

    test "an unknown key_id on an unpublished key aborts and leaves it unpublished" do
      app = enabled_app_fixture()
      api_key_fixture(app)
      key = signing_key_fixture(app, %{"enabled" => false, "key_id" => nil})
      new_key_id = Ecto.UUID.generate()

      stub_remote(fn conn -> echo_remote(conn, 404, ~s|{"errors":{"detail":"Not Found"}}|) end)

      assert {:error, 404, _body} = StreamService.set_signing_key_id(key, new_key_id)
      assert StreamService.get_signing_key!(key.id).key_id == nil
    end

    test "setting a key_id without an enabled API key aborts" do
      app = app_fixture()
      key = signing_key_fixture(app, %{"enabled" => false, "key_id" => nil})

      assert {:error, :no_enabled_api_key} =
               StreamService.set_signing_key_id(key, Ecto.UUID.generate())

      assert StreamService.get_signing_key!(key.id).key_id == nil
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

  describe "decrypt_signing_key/1" do
    test "round-trips the stored private key" do
      app = app_fixture()
      key = signing_key_fixture(app, %{"private_key" => "private_pem_round_trip"})

      assert {:ok, "private_pem_round_trip"} = StreamService.decrypt_signing_key(key)
    end

    test "returns :error for an undecryptable ciphertext" do
      key = %StreamServiceSigningKey{private_key: "not-a-ciphertext"}

      assert :error = StreamService.decrypt_signing_key(key)
    end
  end

  describe "self_signing_parameters/0" do
    test "returns the self app's first enabled published key with the private key decrypted" do
      app = app_fixture()
      key = signing_key_fixture(app, %{"private_key" => "private_pem_self"})
      assert {:ok, app} = StreamService.mark_app_self(app)
      assert {:ok, _enabled} = StreamService.enable_app(app)

      assert {:ok,
              %{
                application_id: application_id,
                key_id: key_id,
                private_key: "private_pem_self",
                algorithm: "RS256"
              }} = StreamService.self_signing_parameters()

      assert application_id == app.id
      assert key_id == key.key_id
    end

    test "selects the earliest enabled published key by inserted_at" do
      app = app_fixture()
      second = signing_key_fixture(app, %{"private_key" => "private_pem_second"})
      first = signing_key_fixture(app, %{"private_key" => "private_pem_first"})
      assert {:ok, app} = StreamService.mark_app_self(app)
      assert {:ok, _enabled} = StreamService.enable_app(app)

      backdate_signing_key(first, ~N[2020-01-01 00:00:00])

      assert {:ok, %{key_id: key_id, private_key: "private_pem_first"}} =
               StreamService.self_signing_parameters()

      assert key_id == first.key_id
      refute key_id == second.key_id
    end

    test "skips disabled, unpublished, and deleted keys" do
      app = app_fixture()
      assert {:ok, app} = StreamService.mark_app_self(app)
      assert {:ok, _enabled} = StreamService.enable_app(app)

      disabled = signing_key_fixture(app, %{"enabled" => false})
      unpublished = signing_key_fixture(app, %{"key_id" => nil})
      deleted = signing_key_fixture(app)

      Repo.update_all(
        from(k in StreamServiceSigningKey, where: k.id == ^deleted.id),
        set: [deleted_at: DateTime.utc_now(), private_key: nil]
      )

      for key <- [disabled, unpublished, deleted] do
        backdate_signing_key(key, ~N[2020-01-01 00:00:00])
      end

      published = signing_key_fixture(app, %{"private_key" => "private_pem_published"})
      backdate_signing_key(published, ~N[2020-01-02 00:00:00])

      assert {:ok, %{key_id: key_id, private_key: "private_pem_published"}} =
               StreamService.self_signing_parameters()

      assert key_id == published.key_id
    end

    test "returns {:error, :no_self_app} when no app is marked self" do
      app = enabled_app_fixture()
      signing_key_fixture(app)

      assert {:error, :no_self_app} = StreamService.self_signing_parameters()
    end

    test "returns {:error, :no_self_app} when the self app is disabled" do
      app = app_fixture()
      signing_key_fixture(app)
      assert {:ok, _marked} = StreamService.mark_app_self(app)

      assert {:error, :no_self_app} = StreamService.self_signing_parameters()
    end

    test "returns {:error, :no_enabled_signing_key} when the self app has no published key" do
      app = app_fixture()
      _unpublished = signing_key_fixture(app, %{"key_id" => nil})
      assert {:ok, app} = StreamService.mark_app_self(app)
      assert {:ok, _enabled} = StreamService.enable_app(app)

      assert {:error, :no_enabled_signing_key} = StreamService.self_signing_parameters()
    end

    test "returns {:error, :no_enabled_signing_key} when the private key fails to decrypt" do
      app = app_fixture()
      key = signing_key_fixture(app)
      assert {:ok, app} = StreamService.mark_app_self(app)
      assert {:ok, _enabled} = StreamService.enable_app(app)

      Repo.update_all(
        from(k in StreamServiceSigningKey, where: k.id == ^key.id),
        set: [private_key: "not-a-ciphertext"]
      )

      assert {:error, :no_enabled_signing_key} = StreamService.self_signing_parameters()
    end
  end

  defp backdate_signing_key(%StreamServiceSigningKey{} = key, inserted_at) do
    Repo.update_all(
      from(k in StreamServiceSigningKey, where: k.id == ^key.id),
      set: [inserted_at: inserted_at]
    )
  end
end
