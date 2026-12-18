defmodule SignalingServer.SharedLink.Token do
  @moduledoc """
  Verifies shared-link conference join JWTs.

  Tokens are minted by the `video_conference` backend, signed with one of the
  portal's signing keys. The `kid` header names the key's record id — the
  public half is resolved via `SignalingServer.Auth.PublicKeyCache` or fetched
  from the signaling server admin portal by
  `SignalingServer.Auth.SignalingAdminKey`, which also declares the key's
  algorithm.
  """

  alias Joken.Signer
  alias SignalingServer.Auth.{PublicKeyCache, SignalingAdminKey}

  @doc """
  Verifies `jwt` for a join to `shared_link_conference:<topic_postfix>`.

  Returns `{:ok, claims}` when the token carries a binary `kid` header whose
  key verifies the signature, a present unexpired `exp`, a `topic_prefix`
  equal to `"shared_link_conference"`, a `topic_postfix` equal to
  `topic_postfix` and to `application_id/shared_link_id` recomposed from the
  binary `application_id`/`shared_link_id` claims, an integer
  `participant_id`, and a `host` equal to the configured server host.
  Any verification failure returns `{:error, :unauthorized}`.
  """
  @spec verify(term(), term()) :: {:ok, Joken.claims()} | {:error, :unauthorized}
  def verify(jwt, topic_postfix) when is_binary(jwt) and is_binary(topic_postfix) do
    with {:ok, kid} <- extract_kid(jwt),
         {:ok, public_key, algorithm} <- get_public_key(kid),
         {:ok, claims} <- verify_token(jwt, public_key, algorithm),
         :ok <- check_claims(claims, topic_postfix) do
      {:ok, claims}
    else
      _ -> {:error, :unauthorized}
    end
  rescue
    _ -> {:error, :unauthorized}
  end

  def verify(_jwt, _topic_postfix), do: {:error, :unauthorized}

  defp extract_kid(jwt) do
    case Joken.peek_header(jwt) do
      {:ok, %{"kid" => kid}} when is_binary(kid) -> {:ok, kid}
      _ -> :error
    end
  end

  defp get_public_key(kid) do
    case PublicKeyCache.lookup(kid) do
      {:ok, _public_key, _algorithm} = cached ->
        cached

      :error ->
        with {:ok, public_key, algorithm} <- SignalingAdminKey.fetch(kid) do
          PublicKeyCache.put(kid, public_key, algorithm)

          {:ok, public_key, algorithm}
        end
    end
  end

  defp verify_token(jwt, public_key, algorithm) do
    Joken.verify_and_validate(
      claims_config(),
      jwt,
      Signer.create(algorithm, %{"pem" => public_key})
    )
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
  defp check_claims(claims, topic_postfix) do
    with true <- is_number(claims["exp"]),
         true <- claims["topic_prefix"] == "shared_link_conference",
         true <- claims["topic_postfix"] == topic_postfix,
         true <- is_binary(claims["application_id"]),
         true <- is_binary(claims["shared_link_id"]),
         true <-
           claims["topic_postfix"] ==
             claims["application_id"] <> "/" <> claims["shared_link_id"],
         true <- is_integer(claims["participant_id"]),
         true <- claims["host"] == server_host() do
      :ok
    else
      _ -> :error
    end
  end

  defp server_host, do: Application.get_env(:signaling_server, :signaling_server_host)
end
