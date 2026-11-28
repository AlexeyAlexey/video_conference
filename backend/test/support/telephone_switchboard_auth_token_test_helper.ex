defmodule VideoConference.TelephoneSwitchboard.AuthTokenTestHelper do
  alias VideoConference.TelephoneSwitchboard.AuthToken
  alias VideoConference.TelephoneSwitchboard.ConnectionCredentials

  # The second argument selects the verification key: a host string
  # resolves the config public key (the `phone_call` signer); a
  # `%{public_key:, algorithm:}` map verifies conference tokens signed
  # by a stream service signing key.
  def parse_and_decode_token_from_uri(uri, host_or_key \\ "local")

  def parse_and_decode_token_from_uri(uri, %{public_key: _, algorithm: _} = signing_key)
      when is_binary(uri) do
    with {:ok, auth_token} <- extract_token_from(uri: uri),
         {:ok, parsed_token} <- parse_token(auth_token, signing_key) do
      {:ok, parsed_token}
    end
  end

  def parse_and_decode_token_from_uri(uri, host) when is_binary(uri) and is_binary(host) do
    with {:ok, auth_token} <- extract_token_from(uri: uri),
         {:ok, parsed_token} <- parse_token(auth_token, host) do
      {:ok, parsed_token}
    end
  end

  def parse_and_decode_token_from_uri(_uri, _host), do: {:error, "uri must be binary"}

  def parse_token(token, host_or_key \\ "local")

  def parse_token(token, %{public_key: public_key, algorithm: algorithm}) do
    AuthToken.verify_token(token, public_key, algorithm)
  end

  def parse_token(token, host) when is_binary(host) do
    with {:ok, public_key} <- ConnectionCredentials.get_public_key_by_host(host),
         {:ok, parsed_token} <-
           AuthToken.verify_token(token, public_key) do
      {:ok, parsed_token}
    end
  end

  @doc """
  Returns the `kid` carried in the JWT header of the token embedded in
  `uri`'s `auth_token` query param.
  """
  def kid_from_uri(uri) do
    with {:ok, auth_token} <- extract_token_from(uri: uri),
         {:ok, header} <- Joken.peek_header(auth_token) do
      {:ok, header["kid"]}
    end
  end

  def extract_token_from(uri: uri) do
    uri = URI.parse(uri)

    URI.decode_query(uri.query || "")
    |> Map.fetch("auth_token")
    |> case do
      {:ok, auth_token} ->
        {:ok, auth_token}

      :error ->
        {:error, "auth token cannot be extracted from uri"}
    end
  end
end
