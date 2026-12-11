defmodule VideoConference.Signaling.AuthToken do
  @moduledoc """
  Signs shared-link signaling join JWTs (RS256) with the private key
  configured via `SIGNALING_SERVER_PRIVATE_KEY`
  (`:video_conference, :signaling_server[:private_key]`). The signaling
  server verifies them against the public half (`JWT_PUBLIC_KEY`).
  """

  use Joken.Config

  alias Joken.Signer

  @doc """
  Signs `params` RS256 with the configured private key, adding the
  default `exp` claim. Returns `{:error, term}` when the key is missing
  or unusable.
  """
  def generate_token(params) when is_map(params) do
    with {:ok, signer} <- signer(),
         {:ok, claims} <- generate_claims(params),
         {:ok, jwt, _claims} <- encode_and_sign(claims, signer) do
      {:ok, jwt}
    end
  rescue
    # An unusable PEM parses into an empty JWK at signer creation and only
    # raises here, at sign time — fail closed instead of crashing.
    error -> {:error, {:signing_failed, error}}
  end

  @doc """
  Verifies `jwt` against `public_pem` (the public half of a signaling
  key pair), running the default claim validation.
  """
  def verify_token(jwt, public_pem) when is_binary(jwt) and is_binary(public_pem) do
    verify_and_validate(jwt, Signer.create("RS256", %{"pem" => normalize_pem(public_pem)}))
  end

  defp signer do
    case signaling_config()[:private_key] do
      pem when is_binary(pem) -> create_signer(pem)
      _ -> {:error, :misconfigured}
    end
  end

  defp create_signer(pem) do
    case Signer.create("RS256", %{"pem" => normalize_pem(pem)}) do
      %Signer{} = signer -> {:ok, signer}
      _ -> {:error, :misconfigured}
    end
  rescue
    _ -> {:error, :misconfigured}
  end

  defp signaling_config do
    Application.get_env(:video_conference, :signaling_server) || []
  end

  # dotenv-style env files carry the PEM with literal "\n" escapes.
  defp normalize_pem(pem), do: String.replace(pem, "\\n", "\n")
end
