defmodule VideoConference.TelephoneSwitchboard.AuthTokenTest do
  use VideoConferenceWeb.ConnCase

  alias VideoConference.AdminPortal.StreamService
  alias VideoConference.TelephoneSwitchboard.AuthToken

  describe "generate_token/2" do
    for algorithm <- ["RS256", "ES256"] do
      test "signs with the supplied #{algorithm} key and carries application_id/key_id in the kid header" do
        algorithm = unquote(algorithm)
        {public_pem, private_pem} = StreamService.generate_key_pair(algorithm)
        application_id = Ecto.UUID.generate()
        key_id = Ecto.UUID.generate()

        assert {:ok, token} =
                 AuthToken.generate_token(%{"from" => 1234}, %{
                   application_id: application_id,
                   key_id: key_id,
                   private_key: private_pem,
                   algorithm: algorithm
                 })

        assert {:ok, header} = Joken.peek_header(token)
        assert header["kid"] == "#{application_id}/#{key_id}"
        assert header["alg"] == algorithm

        assert {:ok, %{"from" => 1234}} =
                 AuthToken.verify_token(token, public_pem, algorithm)
      end
    end
  end
end
