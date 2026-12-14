defmodule VideoConference.SignalingServerAdminPortal.ApiKeySecretTest do
  use ExUnit.Case, async: true

  alias VideoConference.SignalingServerAdminPortal.ApiKeySecret

  describe "generate/2" do
    test "produces a sigak_<uuid>_<random> secret" do
      prefix_id = Ecto.UUID.generate()
      secret = ApiKeySecret.generate("sigak", prefix_id)

      assert [env_prefix, ^prefix_id, random] = String.split(secret, "_", parts: 3)
      assert env_prefix == "sigak"
      assert byte_size(random) == 43
      assert random =~ ~r/^[A-Za-z0-9_-]+$/
    end

    test "the embedded prefix matches prefix/2" do
      prefix_id = Ecto.UUID.generate()
      secret = ApiKeySecret.generate("sigak", prefix_id)

      assert String.starts_with?(secret, ApiKeySecret.prefix("sigak", prefix_id) <> "_")
      assert ApiKeySecret.prefix("sigak", prefix_id) == "sigak_" <> prefix_id
    end

    test "generates unique secrets" do
      prefix_id = Ecto.UUID.generate()

      assert ApiKeySecret.generate("sigak", prefix_id) !=
               ApiKeySecret.generate("sigak", prefix_id)
    end
  end

  describe "hash/1 and verify/2" do
    test "a secret verifies against its own hash only" do
      secret = ApiKeySecret.generate("sigak", Ecto.UUID.generate())
      hashed = ApiKeySecret.hash(secret)

      assert hashed != secret
      assert ApiKeySecret.verify(secret, hashed)
      refute ApiKeySecret.verify("wrong", hashed)
    end
  end
end
