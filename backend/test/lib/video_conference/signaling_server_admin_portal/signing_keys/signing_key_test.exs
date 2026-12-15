defmodule VideoConference.SignalingServerAdminPortal.SigningKeys.SigningKeyTest do
  use VideoConference.DataCase, async: false

  import VideoConference.SignalingServerAdminPortalFixtures

  alias VideoConference.SignalingServerAdminPortal.KeyEncryption
  alias VideoConference.SignalingServerAdminPortal.Repo, as: PortalRepo
  alias VideoConference.SignalingServerAdminPortal.SigningKeys.SigningKey

  defp valid_attrs(attrs \\ %{}) do
    {public_pem, private_pem} = signing_key_pair_fixture("RS256")

    Enum.into(attrs, %{
      "name" => unique_signing_key_name(),
      "algorithm" => "RS256",
      "public_key" => public_pem,
      "private_key" => private_pem,
      "enabled" => true
    })
  end

  describe "changeset/2" do
    test "requires name, public_key, and private_key" do
      changeset = SigningKey.changeset(%SigningKey{}, %{})

      assert %{
               name: ["can't be blank"],
               public_key: ["can't be blank"],
               private_key: ["can't be blank"]
             } = errors_on(changeset)

      assert Ecto.Changeset.get_field(changeset, :algorithm) == "RS256"
    end

    test "rejects an unsupported algorithm" do
      changeset =
        SigningKey.changeset(%SigningKey{}, valid_attrs(%{"algorithm" => "HS256"}))

      assert %{algorithm: ["is invalid"]} = errors_on(changeset)
    end

    test "rejects an unparseable private key" do
      changeset =
        SigningKey.changeset(
          %SigningKey{},
          valid_attrs(%{
            "private_key" => "-----BEGIN PRIVATE KEY-----\nnope\n-----END PRIVATE KEY-----"
          })
        )

      assert %{private_key: ["is not a valid private key"]} = errors_on(changeset)
    end

    test "rejects a public key pasted as the private key" do
      {public_pem, _private_pem} = signing_key_pair_fixture("RS256")

      changeset =
        SigningKey.changeset(
          %SigningKey{},
          valid_attrs(%{"public_key" => public_pem, "private_key" => public_pem})
        )

      assert %{private_key: ["is not a valid private key"]} = errors_on(changeset)
    end

    test "rejects a private key whose type does not fit the algorithm" do
      changeset =
        SigningKey.changeset(%SigningKey{}, valid_attrs(%{"algorithm" => "ES256"}))

      assert %{algorithm: ["requires an EC P-256 private key"]} = errors_on(changeset)
    end

    test "accepts an EC pair for an EC algorithm" do
      {public_pem, private_pem} = signing_key_pair_fixture("ES384")

      changeset =
        SigningKey.changeset(
          %SigningKey{},
          valid_attrs(%{
            "algorithm" => "ES384",
            "public_key" => public_pem,
            "private_key" => private_pem
          })
        )

      assert changeset.valid?
      refute Map.has_key?(errors_on(changeset), :algorithm)
    end

    test "rejects a public key that does not match the private key" do
      {other_public_pem, _other_private} = signing_key_pair_fixture("RS256")

      changeset =
        SigningKey.changeset(
          %SigningKey{},
          valid_attrs(%{"public_key" => other_public_pem})
        )

      assert %{public_key: ["does not match the private key"]} = errors_on(changeset)
    end

    test "stores private_key as ciphertext only" do
      attrs = valid_attrs()

      {:ok, key} =
        %SigningKey{}
        |> SigningKey.changeset(attrs)
        |> PortalRepo.insert()

      assert is_binary(key.private_key)
      assert key.private_key != attrs["private_key"]
      refute key.private_key =~ "PRIVATE KEY"
      assert {:ok, plaintext} = KeyEncryption.decrypt(key.private_key)
      assert plaintext == attrs["private_key"]
    end
  end

  describe "delete_changeset/2" do
    test "sets deleted_at and nulls private_key in the same write" do
      key = signing_key_fixture()

      {:ok, deleted} =
        key
        |> SigningKey.delete_changeset(DateTime.utc_now())
        |> PortalRepo.update(stale_error_field: :lock_version)

      assert deleted.deleted_at != nil
      assert deleted.private_key == nil
    end
  end

  describe "supported_algorithms/0 and jose_key_params/1" do
    test "supported_algorithms/0 lists the documented set" do
      assert SigningKey.supported_algorithms() ==
               ~w(ES256 ES384 ES512 EdDSA RS256 RS384 RS512)
    end

    test "jose_key_params/1 returns generation params for a supported algorithm" do
      assert SigningKey.jose_key_params("ES256") == {:ec, "P-256"}
    end

    test "jose_key_params/1 raises for an unsupported algorithm" do
      assert_raise KeyError, fn -> SigningKey.jose_key_params("HS256") end
    end
  end
end
