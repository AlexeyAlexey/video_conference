defmodule VideoConference.Signaling.AuthTokenTest do
  use VideoConference.DataCase

  alias VideoConference.AdminPortal.StreamService
  alias VideoConference.Signaling.AuthToken
  alias VideoConference.Signaling.AuthTokenTestHelper

  defp stub_private_key do
    {public_pem, private_pem} = StreamService.generate_key_pair("RS256")

    # dotenv-style env files carry the PEM with literal "\n" escapes.
    AuthTokenTestHelper.stub_signaling_config(
      url: "ws://127.0.0.1:4100/socket",
      private_key: String.replace(private_pem, "\n", "\\n")
    )

    public_pem
  end

  describe "generate_token/1" do
    test "mints a token carrying the given claims plus a future exp" do
      public_pem = stub_private_key()

      assert {:ok, jwt} =
               AuthToken.generate_token(%{
                 topic_prefix: "shared_link_conference:",
                 shared_link_id: "link123",
                 participant_id: 42
               })

      assert {:ok, claims} = AuthToken.verify_token(jwt, public_pem)
      assert claims["topic_prefix"] == "shared_link_conference:"
      assert claims["shared_link_id"] == "link123"
      assert claims["participant_id"] == 42
      assert is_integer(claims["participant_id"])
      assert is_number(claims["exp"]) and claims["exp"] > Joken.current_time()
    end

    test "verifies against the throwaway env pair's public half" do
      assert {:ok, jwt} =
               AuthToken.generate_token(%{
                 topic_prefix: "shared_link_conference:",
                 shared_link_id: "link123",
                 participant_id: 7
               })

      assert {:ok, claims} = AuthTokenTestHelper.verify_token(jwt)
      assert claims["shared_link_id"] == "link123"
      assert claims["participant_id"] == 7
    end

    test "returns an error when the private key is not configured" do
      AuthTokenTestHelper.stub_signaling_config(url: "ws://127.0.0.1:4100/socket")

      assert {:error, _} = AuthToken.generate_token(%{shared_link_id: "link123"})
    end

    test "returns an error when the private key is not a usable key" do
      AuthTokenTestHelper.stub_signaling_config(
        url: "ws://127.0.0.1:4100/socket",
        private_key: "not-a-pem"
      )

      assert {:error, _} = AuthToken.generate_token(%{shared_link_id: "link123"})
    end
  end
end
