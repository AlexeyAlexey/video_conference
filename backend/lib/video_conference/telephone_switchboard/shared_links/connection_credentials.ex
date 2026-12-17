defmodule VideoConference.TelephoneSwitchboard.SharedLinks.ConnectionCredentials do
  @moduledoc """
  Provides conference credentials for a shared link: resolves the
  link by `link_id`, enforces its password requirement when one is
  set, and asks the self stream service for the per-type stream
  server to connect to.
  """

  require Logger

  alias VideoConference.AdminPortal.StreamService
  alias VideoConference.AdminPortal.StreamService.RestAPI
  alias VideoConference.Signaling
  alias VideoConference.TelephoneSwitchboard.ConnectionCredentials
  alias VideoConference.TelephoneSwitchboard.SharedLinks
  alias VideoConference.TelephoneSwitchboard.SharedLinks.SharedLink

  def execute(link_id: link_id, password: password, stream_types: stream_types)
      when is_binary(link_id) and is_binary(password) do
    with {:ok, shared_link} <- SharedLinks.one_by(link_id: link_id),
         :ok <- check_password_if_required(shared_link, password),
         {:ok, credentials} <-
           provide_credentials(shared_link, link_id: link_id, stream_types: stream_types) do
      {:ok, credentials}
    end
  end

  def execute(link_id: link_id, stream_types: stream_types)
      when is_binary(link_id) do
    with {:ok, shared_link} <- SharedLinks.one_by(link_id: link_id),
         :ok <- check_password_if_required(shared_link),
         {:ok, credentials} <-
           provide_credentials(shared_link, link_id: link_id, stream_types: stream_types) do
      {:ok, credentials}
    end
  end

  defp provide_credentials(%SharedLink{} = shared_link,
         link_id: link_id,
         stream_types: stream_types
       )
       when is_list(stream_types) do
    # TODO: use proper participant id
    participant_id = System.unique_integer([:positive, :monotonic])

    keys =
      for type <- stream_types,
          do: %{key: "#{link_id}/#{type}", country_code: link_country(shared_link)}

    with {:ok, host, secret} <- self_credential(),
         {:ok, signing_parameters} <- self_signing_parameters(),
         {:ok, entries} <- connection_info(host, secret, keys),
         {:ok, credentials} <-
           build_credentials(entries, link_id, stream_types, participant_id, signing_parameters),
         {:ok, signaling_credentials} <-
           Signaling.SharedLink.connection_credentials(
             link_id: link_id,
             participant_id: participant_id,
             country_code: link_country(shared_link)
           ) do
      {:ok,
       credentials
       |> Map.put("participant_id", participant_id)
       |> Map.merge(signaling_credentials)}
    end
  end

  # The shared link's stored country is the single source of the
  # resolution country; a link with no country set resolves the "any"
  # wildcard over the whole assigned pool.
  defp link_country(%SharedLink{} = shared_link), do: SharedLink.country(shared_link)

  defp self_credential do
    case StreamService.self_credential() do
      {:ok, host, secret} ->
        {:ok, host, secret}

      {:error, error} ->
        Logger.error("Failed to resolve the self stream service credential: #{inspect(error)}")
        {:error, :service_unavailable}
    end
  end

  defp self_signing_parameters do
    case StreamService.self_signing_parameters() do
      {:ok, signing_parameters} ->
        {:ok, signing_parameters}

      {:error, error} ->
        Logger.error("Failed to resolve the self app signing parameters: #{inspect(error)}")
        {:error, :service_unavailable}
    end
  end

  defp connection_info(host, secret, keys) do
    case RestAPI.connection_info(host, secret, keys) do
      {:ok, entries} when is_list(entries) ->
        {:ok, entries}

      {:error, 422, body} ->
        {:error, remote_error_detail(body)}

      error ->
        Logger.error("Connection info request failed: #{inspect(error)}")
        {:error, :service_unavailable}
    end
  end

  defp remote_error_detail(%{"errors" => %{"detail" => detail}}) when is_binary(detail),
    do: detail

  defp remote_error_detail(_body), do: "No stream server available"

  defp build_credentials(entries, link_id, stream_types, participant_id, signing_parameters) do
    entries_by_key = Map.new(entries, fn entry -> {entry["key"], entry} end)

    Enum.reduce_while(stream_types, {:ok, %{}}, fn type, {:ok, acc} ->
      key = "#{link_id}/#{type}"

      case entries_by_key[key] do
        %{"url" => url} = entry when is_binary(url) ->
          case ConnectionCredentials.for(
                 connection_type: "conference",
                 stream_type: type,
                 conference_id: link_id,
                 participant_id: participant_id,
                 uri: url,
                 cert_hash: entry["cert_hash"],
                 signing_parameters: signing_parameters
               ) do
            {:ok, cred} -> {:cont, {:ok, Map.merge(acc, cred)}}
            {:error, error} -> {:halt, {:error, error}}
          end

        entry ->
          Logger.error(
            "Connection info entry for #{inspect(key)} is missing or malformed: #{inspect(entry)}"
          )

          {:halt, {:error, :service_unavailable}}
      end
    end)
  end

  defp check_password_if_required(%SharedLink{} = shared_link, password)
       when is_binary(password) do
    if SharedLink.password_required(shared_link) do
      if SharedLink.valid_password?(shared_link, password),
        do: :ok,
        else: {:error, "invalid password"}
    else
      :ok
    end
  end

  defp check_password_if_required(%SharedLink{} = shared_link) do
    if SharedLink.password_required(shared_link) do
      {:error, "requires password"}
    else
      :ok
    end
  end
end
