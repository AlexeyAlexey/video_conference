defmodule VideoConference.StreamServerAdminPortal.AuthTokenTest do
  use VideoConference.DataCase, async: false

  import VideoConference.StreamServerAdminPortalFixtures

  alias VideoConference.StreamServerAdminPortal.AuthToken
  alias VideoConference.StreamServerAdminPortal.SigningKeys

  describe "generate_token/3" do
    test "signs with the key's algorithm, carries its id as kid and the supplied claims" do
      key = signing_key_fixture()
      {:ok, pem} = SigningKeys.decrypt_signing_key(key)
      exp = Joken.current_time() + 300

      assert {:ok, token} =
               AuthToken.generate_token(
                 %{
                   room_id: "room-1",
                   stream_type: "video",
                   participant_id: 7,
                   application_id: "01955e3a-7c1a-7b2e-9f4d-1a2b3c4d5e6f",
                   host: "stream1.example.test",
                   exp: exp
                 },
                 key,
                 pem
               )

      assert {:ok, header} = Joken.peek_header(token)
      assert header["kid"] == key.id
      assert header["alg"] == "RS256"

      assert {:ok, claims} = AuthToken.verify_token(token, key)
      assert claims["room_id"] == "room-1"
      assert claims["stream_type"] == "video"
      assert claims["participant_id"] == 7
      assert claims["application_id"] == "01955e3a-7c1a-7b2e-9f4d-1a2b3c4d5e6f"
      assert claims["host"] == "stream1.example.test"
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
