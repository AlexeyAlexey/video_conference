defmodule VideoConference.SignalingServerAdminPortal.SigningKeysTest do
  use VideoConference.DataCase, async: false

  import VideoConference.SignalingServerAdminPortalFixtures

  alias VideoConference.SignalingServerAdminPortal.KeyEncryption
  alias VideoConference.SignalingServerAdminPortal.Repo, as: PortalRepo
  alias VideoConference.SignalingServerAdminPortal.SigningKeys
  alias VideoConference.SignalingServerAdminPortal.SigningKeys.SigningKey

  defp paste_attrs(attrs) do
    {public_pem, private_pem} = signing_key_pair_fixture("RS256")

    Enum.into(attrs, %{
      "name" => unique_signing_key_name(),
      "algorithm" => "RS256",
      "public_key" => public_pem,
      "private_key" => private_pem,
      "enabled" => true
    })
  end

  describe "list_signing_keys/0" do
    test "returns live keys ordered by name" do
      b = signing_key_fixture(%{"name" => "b-key"})
      a = signing_key_fixture(%{"name" => "a-key"})
      deleted = signing_key_fixture(%{"name" => "gone"})
      {:ok, _} = SigningKeys.delete_signing_key(deleted)

      assert [%SigningKey{id: a_id}, %SigningKey{id: b_id}] =
               SigningKeys.list_signing_keys()

      assert a_id == a.id
      assert b_id == b.id
    end

    test "returns an empty list when there are no keys" do
      assert SigningKeys.list_signing_keys() == []
    end
  end

  describe "get_signing_key!/1" do
    test "returns the key" do
      key = signing_key_fixture()
      assert SigningKeys.get_signing_key!(key.id).id == key.id
    end

    test "raises for a deleted key" do
      key = signing_key_fixture()
      {:ok, _} = SigningKeys.delete_signing_key(key)

      assert_raise Ecto.NoResultsError, fn -> SigningKeys.get_signing_key!(key.id) end
    end
  end

  describe "get_enabled_signing_key/1" do
    test "returns the enabled key" do
      key = signing_key_fixture()

      assert {:ok, %SigningKey{} = fetched} = SigningKeys.get_enabled_signing_key(key.id)
      assert fetched.id == key.id
    end

    test "returns :not_found for an unknown id" do
      assert SigningKeys.get_enabled_signing_key(Ecto.UUID.generate()) ==
               {:error, :not_found}
    end

    test "returns :not_found for a disabled key" do
      {:ok, key} = SigningKeys.disable_signing_key(signing_key_fixture())

      assert SigningKeys.get_enabled_signing_key(key.id) == {:error, :not_found}
    end

    test "returns :not_found for a deleted key" do
      {:ok, key} = SigningKeys.delete_signing_key(signing_key_fixture())

      assert SigningKeys.get_enabled_signing_key(key.id) == {:error, :not_found}
    end
  end

  describe "create_signing_key/1" do
    test "registers a pasted pair, storing only encrypted private key" do
      attrs = paste_attrs(%{"name" => "prod"})
      private_pem = attrs["private_key"]

      assert {:ok, %SigningKey{} = key} = SigningKeys.create_signing_key(attrs)

      assert key.name == "prod"
      assert key.algorithm == "RS256"
      assert key.enabled == true
      assert key.public_key == attrs["public_key"]
      assert key.private_key != private_pem
      refute key.private_key =~ "PRIVATE KEY"
      assert {:ok, ^private_pem} = KeyEncryption.decrypt(key.private_key)
    end

    test "rejects an incoherent pair" do
      attrs = paste_attrs(%{"private_key" => "not a key"})

      assert {:error, changeset} = SigningKeys.create_signing_key(attrs)
      assert %{private_key: ["is not a valid private key"]} = errors_on(changeset)
      assert SigningKeys.list_signing_keys() == []
    end
  end

  describe "generate_signing_key/1" do
    test "generates and registers a pair, returning the public pem once" do
      assert {:ok, %SigningKey{} = key, public_pem} =
               SigningKeys.generate_signing_key(%{"name" => "gen", "algorithm" => "ES256"})

      assert key.name == "gen"
      assert key.algorithm == "ES256"
      assert key.public_key == public_pem
      assert public_pem =~ "BEGIN PUBLIC KEY"
      assert is_binary(key.private_key)
      refute key.private_key =~ "PRIVATE KEY"
    end

    test "defaults the algorithm to RS256" do
      assert {:ok, %SigningKey{algorithm: "RS256"}, _pem} =
               SigningKeys.generate_signing_key(%{"name" => "gen"})
    end

    test "rejects an unsupported algorithm" do
      assert {:error, changeset} =
               SigningKeys.generate_signing_key(%{"name" => "gen", "algorithm" => "HS256"})

      assert %{algorithm: ["is invalid"]} = errors_on(changeset)
      assert SigningKeys.list_signing_keys() == []
    end
  end

  describe "generate_key_pair/1" do
    test "returns a matching public/private PEM pair" do
      {public_pem, private_pem} = SigningKeys.generate_key_pair("EdDSA")

      assert public_pem =~ "BEGIN PUBLIC KEY"
      assert private_pem =~ "PRIVATE KEY"
    end
  end

  describe "rename_signing_key/2" do
    test "renames without touching other fields and bumps lock_version" do
      key = signing_key_fixture()

      assert {:ok, renamed} = SigningKeys.rename_signing_key(key, "renamed")

      assert renamed.name == "renamed"
      assert renamed.lock_version == key.lock_version + 1
      assert renamed.public_key == key.public_key
      assert renamed.private_key == key.private_key
      assert renamed.algorithm == key.algorithm
    end

    test "fails on a stale copy" do
      key = signing_key_fixture()
      assert {:ok, _} = SigningKeys.rename_signing_key(key, "first")

      assert {:error, changeset} = SigningKeys.rename_signing_key(key, "second")
      assert %{lock_version: ["is stale"]} = errors_on(changeset)
      assert SigningKeys.get_signing_key!(key.id).name == "first"
    end
  end

  describe "enable_signing_key/1 and disable_signing_key/1" do
    test "toggle the flag and bump lock_version" do
      key = signing_key_fixture(%{"enabled" => true})

      assert {:ok, disabled} = SigningKeys.disable_signing_key(key)
      assert disabled.enabled == false
      assert disabled.lock_version == key.lock_version + 1

      assert {:ok, enabled} = SigningKeys.enable_signing_key(disabled)
      assert enabled.enabled == true
      assert enabled.lock_version == key.lock_version + 2
    end

    test "fails on a stale copy" do
      key = signing_key_fixture(%{"enabled" => true})
      assert {:ok, _} = SigningKeys.rename_signing_key(key.id, "bumped")

      assert {:error, changeset} = SigningKeys.disable_signing_key(key)
      assert %{lock_version: ["is stale"]} = errors_on(changeset)
      assert SigningKeys.get_signing_key!(key.id).enabled == true
    end
  end

  describe "delete_signing_key/1" do
    test "soft-deletes the key and wipes its private key" do
      key = signing_key_fixture()

      assert {:ok, _} = SigningKeys.delete_signing_key(key)

      assert SigningKeys.list_signing_keys() == []
      assert_raise Ecto.NoResultsError, fn -> SigningKeys.get_signing_key!(key.id) end

      row = PortalRepo.get(SigningKey, key.id)
      assert row.deleted_at != nil
      assert row.private_key == nil
    end

    test "fails on a stale copy" do
      key = signing_key_fixture()
      assert {:ok, _} = SigningKeys.rename_signing_key(key.id, "bumped")

      assert {:error, changeset} = SigningKeys.delete_signing_key(key)
      assert %{lock_version: ["is stale"]} = errors_on(changeset)
      assert SigningKeys.get_signing_key!(key.id).deleted_at == nil
    end
  end

  describe "first_enabled_signing_key/0" do
    test "returns nil when there are no keys" do
      assert SigningKeys.first_enabled_signing_key() == nil
    end

    test "returns nil when every key is disabled" do
      {:ok, _} = SigningKeys.disable_signing_key(signing_key_fixture())

      assert SigningKeys.first_enabled_signing_key() == nil
    end

    test "skips disabled and deleted keys" do
      {:ok, _} = SigningKeys.disable_signing_key(signing_key_fixture())
      {:ok, _} = SigningKeys.delete_signing_key(signing_key_fixture())
      live = signing_key_fixture()

      assert SigningKeys.first_enabled_signing_key().id == live.id
    end

    test "returns the earliest-inserted enabled key" do
      disabled_first = signing_key_fixture()
      first = signing_key_fixture()
      second = signing_key_fixture()

      {:ok, _} = SigningKeys.disable_signing_key(disabled_first)

      # inserted_at has second precision; pin it so ordering is
      # deterministic.
      PortalRepo.update_all(
        from(k in SigningKey, where: k.id == ^second.id),
        set: [inserted_at: NaiveDateTime.add(first.inserted_at, -60, :second)]
      )

      assert SigningKeys.first_enabled_signing_key().id == second.id
    end
  end

  describe "decrypt_signing_key/1" do
    test "decrypts the stored private key" do
      {public_pem, private_pem} = signing_key_pair_fixture()

      key =
        signing_key_fixture(%{"public_key" => public_pem, "private_key" => private_pem})

      assert {:ok, ^private_pem} = SigningKeys.decrypt_signing_key(key)
    end

    test "returns :error for a nil or undecryptable ciphertext" do
      assert SigningKeys.decrypt_signing_key(%SigningKey{private_key: nil}) == :error

      assert SigningKeys.decrypt_signing_key(%SigningKey{private_key: "not-encrypted"}) ==
               :error
    end
  end

  describe "change_signing_key/2" do
    test "returns a changeset for tracking changes" do
      key = signing_key_fixture()
      assert %Ecto.Changeset{} = SigningKeys.change_signing_key(key)
    end
  end
end
