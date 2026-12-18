defmodule StreamServer.AuthUserConnection do
  require Logger

  alias StreamServer.Auth.PublicKeyCache
  alias StreamServer.Auth.StreamAdminKey

  def auth(auth_token) when is_binary(auth_token) do
    with :ok <- check_if_auth_token_present(auth_token),
         {:ok, kid} <- extract_kid(auth_token),
         {:ok, public_key, algorithm} <- get_public_key(kid),
         {:ok, claims} <-
           StreamServer.AuthToken.verify_token(auth_token, public_key, algorithm),
         {:ok, room_id} <- select_room_id(claims),
         {:ok, application_id} <- select_application_id(claims),
         {:ok, participant_id} <- select_participant_id(claims),
         {:ok, stream_type} <- select_stream_type(claims) do
      {:ok,
       %{
         room_id: room_id,
         application_id: application_id,
         participant_id: participant_id,
         stream_type: stream_type,
         custom_params: Map.get(claims, "custom_params", %{})
       }}
    else
      {:error, :signature_error} ->
        {:error, "user cannot be authenticated"}

      {:error, error}
      when error in [
             "kid is missing or malformed",
             "public key cannot be fetched",
             "auth token is required",
             "room_id is reuired",
             "application_id is reuired",
             "participant_id is reuired",
             "stream_type is reuired"
           ] ->
        {:error, error}

      error ->
        inspect(error)
        |> Logger.error()

        {:error, "unexpected error"}
    end
  end

  def auth(_) do
    {:error, "user cannot be authenticated. Auth token is not presented"}
  end

  defp check_if_auth_token_present(auth_token) when bit_size(auth_token) == 0 do
    {:error, "auth token is required"}
  end

  defp check_if_auth_token_present(_), do: :ok

  defp extract_kid(auth_token) do
    case Joken.peek_header(auth_token) do
      {:ok, %{"kid" => kid}} when is_binary(kid) -> {:ok, kid}
      _ -> {:error, "kid is missing or malformed"}
    end
  end

  defp get_public_key(kid) do
    case PublicKeyCache.lookup(kid) do
      {:ok, _public_key, _algorithm} = cached ->
        cached

      :error ->
        with {:ok, public_key, algorithm} <- StreamAdminKey.fetch(kid) do
          PublicKeyCache.put(kid, public_key, algorithm)

          {:ok, public_key, algorithm}
        end
    end
  end

  defp select_room_id(%{"room_id" => room_id}) when is_binary(room_id) do
    {:ok, room_id}
  end

  defp select_room_id(_), do: {:error, "room_id is reuired"}

  defp select_application_id(%{"application_id" => application_id})
       when is_binary(application_id) do
    {:ok, application_id}
  end

  defp select_application_id(_), do: {:error, "application_id is reuired"}

  defp select_participant_id(%{"participant_id" => participant_id})
       when is_integer(participant_id) do
    {:ok, participant_id}
  end

  defp select_participant_id(_), do: {:error, "participant_id is reuired"}

  defp select_stream_type(%{"stream_type" => stream_type}) when is_binary(stream_type) do
    {:ok, stream_type}
  end

  defp select_stream_type(_), do: {:error, "stream_type is reuired"}
end
