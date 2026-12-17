defmodule VideoConference.Streaming.SharedLink.ConnectionCredentials do
  @moduledoc """
  Resolves the per-type stream credentials for a shared-link
  conference: one `connection-info` key per stream type pinned on the
  `link_id`, reduced through `Streaming.ConnectionCredentials` into
  `switchboard_*_uri` / `switchboard_*_server_cert_hash` entries signed
  with the self app's signing key.

  A remote 422 surfaces as an error detail string; a missing or
  malformed resolved entry, a missing `self` credential, or a transport
  failure fails closed as `{:error, :service_unavailable}`.
  """

  require Logger

  alias VideoConference.Streaming.ConnectionCredentials
  alias VideoConference.Streaming.ConnectionInfo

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
          do: %{key: "#{link_id}/#{type}", country_code: country_code}

    with {:ok, entries, signing_parameters} <- ConnectionInfo.execute(keys),
         {:ok, credentials} <-
           build_credentials(entries, link_id, stream_types, participant_id, signing_parameters) do
      {:ok, credentials}
    end
  end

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
end
