defmodule VideoConference.SignalingServerAdminPortal.AuthToken do
  @moduledoc """
  Signs signaling join JWTs with a portal `SigningKeys.SigningKey` and
  its decrypted private PEM. The key's `algorithm` selects the signing
  algorithm and its record id rides in the JWT `kid` header, so a
  signaling server can pick the matching public half for verification.
  """

  use Joken.Config

  alias Joken.Signer

  alias VideoConference.SignalingServerAdminPortal.SigningKeys.SigningKey

  @doc """
  Signs `params` with the key's `algorithm` and the given decrypted
  `private_pem`, carrying the key's record id as the JWT `kid` header.
  `params` keys may be atoms or strings — an `exp` supplied in `params`
  is authoritative and suppresses the generated default claim. Returns
  `{:error, term}` when the key material cannot sign.
  """
  def generate_token(params, %SigningKey{} = key, private_pem)
      when is_map(params) and is_binary(private_pem) do
    claims = Map.new(params, fn {claim, value} -> {to_string(claim), value} end)

    with {:ok, claims} <- generate_claims(claims),
         {:ok, jwt, _claims} <- encode_and_sign(claims, signer(key, private_pem)) do
      {:ok, jwt}
    end
  rescue
    # An unusable PEM parses into an empty JWK at signer creation and only
    # raises here, at sign time — fail closed instead of crashing.
    error -> {:error, {:signing_failed, error}}
  end

  @doc """
  Verifies `jwt` against the signing key's stored `public_key`, running
  the default claim validation.
  """
  def verify_token(jwt, %SigningKey{} = key) when is_binary(jwt) do
    verify_and_validate(jwt, Signer.create(key.algorithm, %{"pem" => key.public_key}))
  end

  defp signer(%SigningKey{} = key, private_pem) do
    Signer.create(key.algorithm, %{"pem" => private_pem}, %{"kid" => key.id})
  end
end
