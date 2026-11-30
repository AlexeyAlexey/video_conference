defmodule StreamServer.AuthToken do
  use Joken.Config

  def generate_token(params, private_key, opts \\ []) do
    algorithm = Keyword.get(opts, :algorithm, "RS256")
    headers = Keyword.get(opts, :headers, %{})

    {:ok, claims} =
      generate_claims(params)

    encode_and_sign(claims, private_signer(private_key, algorithm, headers))
    |> case do
      {:ok, jwt, _claims} ->
        {:ok, jwt}

      error ->
        error
    end
  end

  def verify_token(jwt, public_key, algorithm) do
    verify_and_validate(jwt, public_signer(public_key, algorithm))
  end

  defp private_signer(private_key, algorithm, headers) do
    Joken.Signer.create(algorithm, %{"pem" => private_key}, headers)
  end

  defp public_signer(public_key, algorithm) when is_binary(public_key) do
    Joken.Signer.create(algorithm, %{
      "pem" => public_key
    })
  end
end
