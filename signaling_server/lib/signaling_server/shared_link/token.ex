defmodule SignalingServer.SharedLink.Token do
  @moduledoc """
  Verifies shared-link conference join JWTs.

  Tokens are minted by the `video_conference` backend, signed RS256 with the
  stream-service signing key. The public half is configured via `JWT_PUBLIC_KEY`
  (`:signaling_server, :jwt_public_key`).
  """

  alias Joken.Signer

  @doc """
  Verifies `jwt` for a join to `shared_link_conference:<shared_link_id>`.

  Returns `{:ok, claims}` when the signature verifies against the configured
  public key and the token carries a present, unexpired `exp`, a
  `participant_id`, a `shared_link_id` equal to `shared_link_id`, and a
  `topic_prefix` equal to `"shared_link_conference:"`.
  Any verification failure returns `{:error, :unauthorized}`.
  """
  @spec verify(term(), term()) :: {:ok, Joken.claims()} | {:error, :unauthorized}
  def verify(jwt, shared_link_id) when is_binary(jwt) and is_binary(shared_link_id) do
    with {:ok, signer} <- signer(),
         {:ok, claims} <- verify_token(jwt, signer),
         :ok <- check_claims(claims, shared_link_id) do
      {:ok, claims}
    else
      _ -> {:error, :unauthorized}
    end
  end

  def verify(_jwt, _shared_link_id), do: {:error, :unauthorized}

  defp signer do
    case Application.get_env(:signaling_server, :jwt_public_key) do
      pem when is_binary(pem) -> create_signer(pem)
      _ -> :error
    end
  end

  defp create_signer(pem) do
    {:ok, Signer.create("RS256", %{"pem" => normalize_pem(pem)})}
  rescue
    _ -> :error
  end

  # dotenv-style env files carry the PEM with literal "\n" escapes.
  defp normalize_pem(pem), do: String.replace(pem, "\\n", "\n")

  defp verify_token(jwt, signer) do
    Joken.verify_and_validate(claims_config(), jwt, signer)
  rescue
    _ -> :error
  catch
    _, _ -> :error
  end

  defp claims_config do
    Joken.Config.add_claim(%{}, "exp", nil, &(is_number(&1) and &1 > Joken.current_time()))
  end

  # Joken validates claims present in the token only — required claims that are
  # absent must be checked explicitly.
  defp check_claims(claims, shared_link_id) do
    with true <- is_number(claims["exp"]),
         true <- claims["topic_prefix"] == "shared_link_conference:",
         true <- claims["shared_link_id"] == shared_link_id,
         true <- is_binary(claims["participant_id"]) and claims["participant_id"] != "" do
      :ok
    else
      _ -> :error
    end
  end
end
