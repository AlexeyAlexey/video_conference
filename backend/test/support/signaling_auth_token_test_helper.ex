defmodule VideoConference.Signaling.AuthTokenTestHelper do
  @moduledoc """
  Test helpers for signaling join tokens: the public half of the
  throwaway key pair committed as `JWT_PUBLIC_KEY`/`JWT_PRIVATE_KEY` in
  the sibling `signaling_server` repo's test env (the private half backs
  `SIGNALING_SERVER_PRIVATE_KEY` in `.env`/`.env.test`), token
  extraction from a `signaling_server_uri`, and signaling-config stubs.
  """

  import ExUnit.Callbacks

  alias VideoConference.Signaling.AuthToken

  @public_pem """
  -----BEGIN PUBLIC KEY-----
  MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEAqEH2HVheA9+5dIwONoZS
  qk/UEqCll3Y4UpJ17v5TK5sLPaFtS+kILIUeaay3xLRKryi/GZmfcX1g+wEN2PKV
  zAvZUuoL1e5m3FW3A2EssdItuVryQRMb2TdD5CU9dEy5QU5W95YPYboVPi1BHVcn
  vujgpIZP7ZbThovNnVLgE9MX2gYKnXc0tnTQ+nDPRHppkPs7crEf+fcT8SxkOOR4
  0X2CuuyQgJ3SPEhZETxGn+fyUsWL7WKvmpwTYMJF1RjefnhFQrXWj2XCGKAxw9KX
  +yfhzZu9JLjCK2gdzcVilyMd2bDMw7eqeNu+O2ecaLOtDyynYtc11iLvzWyhNGcg
  VQIDAQAB
  -----END PUBLIC KEY-----
  """

  def public_pem, do: @public_pem

  @doc """
  Extracts the `token` query param from a `signaling_server_uri`.
  """
  def token_from_uri(uri) when is_binary(uri) do
    uri = URI.parse(uri)

    URI.decode_query(uri.query || "")
    |> Map.fetch("token")
    |> case do
      {:ok, token} -> {:ok, token}
      :error -> {:error, "token cannot be extracted from uri"}
    end
  end

  @doc """
  Verifies `jwt`'s signature against the signaling public key, running
  the default claim validation, and returns its claims.
  """
  def verify_token(jwt) when is_binary(jwt) do
    AuthToken.verify_token(jwt, @public_pem)
  end

  @doc """
  Replaces the `:video_conference, :signaling_server` config for the
  duration of the test, restoring the previous value on exit.
  """
  def stub_signaling_config(config) do
    previous = Application.get_env(:video_conference, :signaling_server)
    Application.put_env(:video_conference, :signaling_server, config)

    on_exit(fn ->
      if is_nil(previous) do
        Application.delete_env(:video_conference, :signaling_server)
      else
        Application.put_env(:video_conference, :signaling_server, previous)
      end
    end)
  end
end
