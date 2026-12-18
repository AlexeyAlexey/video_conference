defmodule SignalingServer.Test.SharedLinkTokenHelper do
  @moduledoc """
  Mints shared-link conference JWTs for tests.

  Uses the throwaway RSA key pair committed in `.env.test`
  (`JWT_PRIVATE_KEY` / `JWT_PUBLIC_KEY`). Run tests through
  `dotenv -e .env.test mix test` so the variables are loaded.
  """

  alias Joken.Signer

  @kid "key-1"

  @doc "The `kid` the default test signer puts in the token header."
  def kid, do: @kid

  @doc "The test public key PEM — what a stubbed portal returns for `kid/0`."
  def public_key_pem, do: fetch_pem!("JWT_PUBLIC_KEY")

  @doc "The configured server host — echoed into `host` claims."
  def server_host, do: Application.fetch_env!(:signaling_server, :signaling_server_host)

  @doc """
  Claims for a token that verifies for `conference_id`
  (`<application_id>/<shared_link_id>`).
  """
  def valid_claims(conference_id, participant_id \\ 1) do
    [application_id, shared_link_id] = String.split(conference_id, "/", parts: 2)

    %{
      "exp" => Joken.current_time() + 3_600,
      "participant_id" => participant_id,
      "application_id" => application_id,
      "shared_link_id" => shared_link_id,
      "topic_prefix" => "shared_link_conference",
      "topic_postfix" => conference_id,
      "host" => server_host()
    }
  end

  @doc "Mints a JWT carrying `claims`, signed by `signer` (default: test key)."
  def mint(claims, signer \\ signer()) do
    {:ok, token, _claims} = Joken.encode_and_sign(claims, signer)
    token
  end

  @doc """
  Signer for the committed test private key with `kid` in the header.

  Pass `nil` to mint a legacy token without a `kid` header.
  """
  def signer(kid \\ @kid)

  def signer(nil), do: Signer.create("RS256", %{"pem" => fetch_pem!("JWT_PRIVATE_KEY")})

  def signer(kid),
    do: Signer.create("RS256", %{"pem" => fetch_pem!("JWT_PRIVATE_KEY")}, %{"kid" => kid})

  @doc "Signer for a freshly generated RSA key — for wrong-signature tests."
  def other_signer(kid \\ @kid),
    do: Signer.create("RS256", JOSE.JWK.generate_key({:rsa, 2048}), %{"kid" => kid})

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
