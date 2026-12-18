defmodule VideoConference.Streaming.SharedLink.ConnectionCredentials do
  @moduledoc """
  Resolves the per-type stream credentials for a shared-link
  conference by calling the remote `connection-credentials` endpoint
  on the `self` stream service app — one `keys` entry per stream type
  pinned on `conference/<type>/<link_id>` — adapting each returned
  entry by its echoed `stream_type` into `switchboard_<type>_uri` /
  `switchboard_<type>_server_cert_hash` entries.

  A remote 422 surfaces as an error detail string; a missing or
  malformed resolved entry, a missing `self` credential, or a transport
  failure fails closed as `{:error, :service_unavailable}`.
  """

  require Logger

  alias VideoConference.AdminPortal.StreamService
  alias VideoConference.AdminPortal.StreamService.RestAPI

  def execute(
        link_id: link_id,
        country_code: country_code,
        stream_types: stream_types,
        participant_id: participant_id
      )
      when is_binary(link_id) and is_binary(country_code) and is_list(stream_types) and
             is_integer(participant_id) do
    keys =
      for type <- stream_types,
          do: %{
            key: "conference/#{type}/#{link_id}",
            country_code: country_code,
            stream_type: type
          }

    with {:ok, host, secret} <- self_credential(),
         {:ok, entries} <- connection_credentials(host, secret, keys, participant_id),
         {:ok, credentials} <- build_credentials(entries, stream_types) do
      {:ok, credentials}
    end
  end

  defp self_credential do
    case StreamService.self_credential() do
      {:ok, host, secret} ->
        {:ok, host, secret}

      {:error, error} ->
        Logger.error("Failed to resolve the self stream service credential: #{inspect(error)}")

        {:error, :service_unavailable}
    end
  end

  defp connection_credentials(host, secret, keys, participant_id) do
    params = %{keys: keys, participant_id: participant_id}

    case RestAPI.connection_credentials(host, secret, params) do
      {:ok, entries} when is_list(entries) ->
        {:ok, entries}

      {:error, 422, body} ->
        {:error, remote_error_detail(body)}

      error ->
        Logger.error("Connection credentials request failed: #{inspect(error)}")

        {:error, :service_unavailable}
    end
  end

  defp build_credentials(entries, stream_types) do
    entries_by_type = Map.new(entries, &{entry_stream_type(&1), &1})

    Enum.reduce_while(stream_types, {:ok, %{}}, fn type, {:ok, acc} ->
      case entries_by_type[type] do
        %{"uri" => uri} = entry when is_binary(uri) ->
          credentials = %{
            "switchboard_#{type}_uri" => uri,
            "switchboard_#{type}_server_cert_hash" => entry["cert_hash"]
          }

          {:cont, {:ok, Map.merge(acc, credentials)}}

        entry ->
          Logger.error(
            "Connection credentials entry for stream type #{inspect(type)} is missing or malformed: #{inspect(entry)}"
          )

          {:halt, {:error, :service_unavailable}}
      end
    end)
  end

  defp entry_stream_type(%{} = entry), do: entry["stream_type"]
  defp entry_stream_type(_entry), do: nil

  defp remote_error_detail(%{"errors" => %{"detail" => detail}}) when is_binary(detail),
    do: detail

  defp remote_error_detail(_body), do: "No stream server available"
end
