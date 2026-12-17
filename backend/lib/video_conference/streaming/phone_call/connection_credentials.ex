defmodule VideoConference.Streaming.PhoneCall.ConnectionCredentials do
  @moduledoc """
  Resolves the per-type stream credentials for a phone call: one
  `connection-info` key per stream type pinned on the `phone_call_id`,
  reduced through `Streaming.ConnectionCredentials` into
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
        phone_call_id: phone_call_id,
        called_at: called_at,
        country_code: country_code,
        from_host_id: from_host_id,
        from: from,
        to_host_id: to_host_id,
        to: to,
        direction: direction,
        stream_types: stream_types
      )
      when is_binary(country_code) and is_binary(direction) and is_integer(called_at) and
             is_integer(from) and is_integer(to) and is_list(stream_types) do
    keys =
      for type <- stream_types,
          do: %{key: "#{phone_call_id}/#{type}", country_code: country_code}

    with {:ok, entries, signing_parameters} <- ConnectionInfo.execute(keys),
         {:ok, credentials} <-
           build_credentials(
             entries,
             phone_call_id,
             called_at,
             from_host_id,
             from,
             to_host_id,
             to,
             direction,
             stream_types,
             signing_parameters
           ) do
      {:ok, credentials}
    end
  end

  defp build_credentials(
         entries,
         phone_call_id,
         called_at,
         from_host_id,
         from,
         to_host_id,
         to,
         direction,
         stream_types,
         signing_parameters
       ) do
    entries_by_key = Map.new(entries, fn entry -> {entry["key"], entry} end)

    Enum.reduce_while(stream_types, {:ok, %{}}, fn type, {:ok, acc} ->
      key = "#{phone_call_id}/#{type}"

      case entries_by_key[key] do
        %{"url" => url} = entry when is_binary(url) ->
          case ConnectionCredentials.for(
                 connection_type: "phone_call",
                 stream_type: type,
                 from_host_id: from_host_id,
                 from: from,
                 to_host_id: to_host_id,
                 to: to,
                 phone_call_id: phone_call_id,
                 called_at: called_at,
                 direction: direction,
                 host: "local",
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
