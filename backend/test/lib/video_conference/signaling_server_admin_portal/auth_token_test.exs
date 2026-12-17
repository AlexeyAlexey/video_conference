defmodule VideoConference.SignalingServerAdminPortal.AuthTokenTest do
  use VideoConference.DataCase, async: false

  import VideoConference.SignalingServerAdminPortalFixtures

  alias VideoConference.SignalingServerAdminPortal.AuthToken
  alias VideoConference.SignalingServerAdminPortal.SigningKeys

  describe "generate_token/3" do
    test "signs with the key's algorithm, carries its id as kid and the supplied claims" do
      key = signing_key_fixture()
      {:ok, pem} = SigningKeys.decrypt_signing_key(key)
      exp = Joken.current_time() + 300

      assert {:ok, token} =
               AuthToken.generate_token(
                 %{
                   topic_prefix: "shared_link_conference",
                   topic_postfix: "01955e3a-7c1a-7b2e-9f4d-1a2b3c4d5e6f/link123",
                   shared_link_id: "link123",
                   participant_id: 7,
                   application_id: "01955e3a-7c1a-7b2e-9f4d-1a2b3c4d5e6f",
                   host: "sig1.example.test",
                   exp: exp
                 },
                 key,
                 pem
               )

      assert {:ok, header} = Joken.peek_header(token)
      assert header["kid"] == key.id
      assert header["alg"] == "RS256"

      assert {:ok, claims} = AuthToken.verify_token(token, key)
      assert claims["topic_prefix"] == "shared_link_conference"

      assert claims["topic_postfix"] ==
               "01955e3a-7c1a-7b2e-9f4d-1a2b3c4d5e6f/link123"

      assert claims["shared_link_id"] == "link123"
      assert claims["participant_id"] == 7
      assert claims["application_id"] == "01955e3a-7c1a-7b2e-9f4d-1a2b3c4d5e6f"
      assert claims["host"] == "sig1.example.test"
      assert claims["exp"] == exp
    end

    test "a caller-supplied exp overrides the Joken default" do
      key = signing_key_fixture()
      {:ok, pem} = SigningKeys.decrypt_signing_key(key)
      exp = Joken.current_time() + 30

      assert {:ok, token} =
               AuthToken.generate_token(%{exp: exp}, key, pem)

      assert {:ok, claims} = Joken.peek_claims(token)
      assert claims["exp"] == exp
    end

    test "signs with the key's own algorithm" do
      {public_pem, private_pem} = signing_key_pair_fixture("ES256")

      key =
        signing_key_fixture(%{
          "algorithm" => "ES256",
          "public_key" => public_pem,
          "private_key" => private_pem
        })

      {:ok, pem} = SigningKeys.decrypt_signing_key(key)

      assert {:ok, token} = AuthToken.generate_token(%{host: "h"}, key, pem)
      assert {:ok, %{"alg" => "ES256", "kid" => kid}} = Joken.peek_header(token)
      assert kid == key.id
      assert {:ok, %{"host" => "h"}} = AuthToken.verify_token(token, key)
    end

    test "returns an error when the private key is unusable" do
      key = signing_key_fixture()

      assert {:error, _} = AuthToken.generate_token(%{host: "h"}, key, "not-a-pem")
    end
  end
end
