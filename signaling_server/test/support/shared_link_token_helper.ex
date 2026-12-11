defmodule SignalingServer.Test.SharedLinkTokenHelper do
  @moduledoc """
  Mints shared-link conference JWTs for tests.

  Uses the throwaway RSA key pair committed in `.env.test`
  (`JWT_PRIVATE_KEY` / `JWT_PUBLIC_KEY`). Run tests through
  `dotenv -e .env.test mix test` so the variables are loaded.
  """

  alias Joken.Signer

  @doc "The test public key PEM — configured as `:jwt_public_key` in tests."
  def public_key_pem, do: fetch_pem!("JWT_PUBLIC_KEY")

  @doc "Claims for a token that verifies for `shared_link_id`."
  def valid_claims(shared_link_id, participant_id \\ "participant-1") do
    %{
      "exp" => Joken.current_time() + 3_600,
      "participant_id" => participant_id,
      "shared_link_id" => shared_link_id,
      "topic_prefix" => "shared_link_conference:"
    }
  end

  @doc "Mints a JWT carrying `claims`, signed by `signer` (default: test key)."
  def mint(claims, signer \\ signer()) do
    {:ok, token, _claims} = Joken.encode_and_sign(claims, signer)
    token
  end

  @doc "Signer for the committed test private key."
  def signer, do: Signer.create("RS256", %{"pem" => fetch_pem!("JWT_PRIVATE_KEY")})

  @doc "Signer for a freshly generated RSA key — for wrong-signature tests."
  def other_signer, do: Signer.create("RS256", JOSE.JWK.generate_key({:rsa, 2048}))

  defp fetch_pem!(var) do
    case System.get_env(var) do
      nil ->
        raise """
        #{var} is not set — run tests via `dotenv -e .env.test mix test`.
        """

      pem ->
        String.replace(pem, "\\n", "\n")
    end
  end
end
