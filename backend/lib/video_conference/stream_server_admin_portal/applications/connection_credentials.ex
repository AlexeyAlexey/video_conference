defmodule VideoConference.StreamServerAdminPortal.Applications.ConnectionCredentials do
  @moduledoc """
  Resolves an application's stream server connection credentials —
  the connect-ready `uri`, the `cert_hash` (when stored), and a
  signed join JWT — per requested `{key, country_code, stream_type}`
  entry.

  Each entry's server is rendezvous-selected (HRW) over the
  application's assigned pool in the entry's country — or, for the
  `"any"` wildcard, over the whole assigned pool including servers
  without a `country` — via `Applications.stream_servers/1`, the same
  selection `ConnectionInfo` uses. Every JWT is signed by the portal's
  first enabled, non-deleted signing key.
  """

  require Logger

  alias VideoConference.Countries
  alias VideoConference.StreamServerAdminPortal.Applications
  alias VideoConference.StreamServerAdminPortal.AuthToken
  alias VideoConference.StreamServerAdminPortal.SigningKeys
  alias VideoConference.StreamServerAdminPortal.SigningKeys.SigningKey

  @stream_types ["video", "audio", "any"]
  @key_max_length 64

  @doc """
  Returns the maximum allowed length of a `key` — the opaque room
  identifier embedded verbatim in the join JWT's `room_id` claim.
  """
  def key_max_length, do: @key_max_length

  @doc """
  Resolves `keys` — a list of `{"key", "country_code", "stream_type"}`
  entries (atom- or string-keyed maps) — to a list of `%{key:,
  country_code:, stream_type:, uri:, cert_hash?:, token:}` entries,
  one per requested entry in request order.

  Each `key` is a non-empty string of at most `key_max_length/0`
  characters embedded verbatim in the entry's JWT `room_id` claim — it
  must not carry sensitive information. `country_code` is a supported
  ISO alpha-2 code (`Countries`) or the `"any"` wildcard, matched
  case-insensitively and echoed normalized to lowercase; `stream_type`
  is one of `"video"`,
  `"audio"`, `"any"`. A malformed entry returns
  `{:error, :invalid_keys}`; a non-integer `participant_id` returns
  `{:error, :invalid_params}`.

  Selection is stateless: `key` is hashed with each server id and the
  highest-ranked server wins, so every participant of a `key` lands on
  the same stream server while the assigned pool is unchanged. `load`
  does not participate.

  Returns `{:error, :unprocessable_entity, codes}` naming the unique
  normalized codes whose country has no assigned server — `"any"` is
  unsatisfiable only when the application has no assigned servers at
  all — and `{:error, :service_unavailable}` when no usable signing
  key exists or a token cannot be signed; a failure fails the whole
  request, no partial results are returned.

  `exp` is the join JWT's expiry in unix seconds.
  """
  def execute(
        application_id: application_id,
        keys: keys,
        participant_id: participant_id,
        exp: exp
      )
      when is_list(keys) do
    with {:ok, entries} <- convert(keys),
         :ok <- validate(entries),
         :ok <- validate_participant_id(participant_id),
         {:ok, pools} <- pools(application_id, entries),
         {:ok, signing_key, pem} <- usable_signing_key() do
      issue_credentials(application_id, entries, pools, participant_id, exp, signing_key, pem)
    end
  end

  defp convert(keys) do
    {:ok, Enum.map(keys, &entry/1)}
  end

  defp entry(%{"key" => key, "country_code" => country_code, "stream_type" => stream_type}),
    do: entry(%{key: key, country_code: country_code, stream_type: stream_type})

  defp entry(%{key: key, country_code: country_code, stream_type: stream_type})
       when is_binary(country_code),
       do: %{
         key: key,
         country_code: String.downcase(country_code),
         stream_type: stream_type
       }

  defp entry(entry) when is_map(entry),
    do: Map.take(entry, [:key, :country_code, :stream_type])

  defp entry(_entry), do: %{}

  defp validate(entries) do
    if Enum.all?(entries, &valid_entry?/1) do
      :ok
    else
      {:error, :invalid_keys}
    end
  end

  defp valid_entry?(%{key: key, country_code: country_code, stream_type: stream_type})
       when is_binary(key) and is_binary(country_code) and is_binary(stream_type) do
    key != "" and String.length(key) <= @key_max_length and
      (country_code == "any" or Countries.code_exist?(country_code)) and
      stream_type in @stream_types
  end

  defp valid_entry?(_entry), do: false

  defp validate_participant_id(participant_id) when is_integer(participant_id), do: :ok
  defp validate_participant_id(_participant_id), do: {:error, :invalid_params}

  defp pools(application_id, entries) do
    codes = entries |> Enum.map(& &1.country_code) |> Enum.uniq()

    pools =
      Applications.stream_servers(
        application_id: application_id,
        country_codes: pool_codes(codes)
      )
      |> put_any_pool("any" in codes)

    unsatisfiable = for code <- codes, not Map.has_key?(pools, code), do: code

    if unsatisfiable == [] do
      {:ok, pools}
    else
      {:error, :unprocessable_entity, unsatisfiable}
    end
  end

  # "any" resolves over the whole assigned pool, so it widens the fetch
  # to every assigned server; the per-country groups still resolve the
  # concrete codes.
  defp pool_codes(codes), do: if("any" in codes, do: [], else: codes)

  defp put_any_pool(pools, false), do: pools

  defp put_any_pool(pools, true) do
    case pools |> Map.values() |> List.flatten() do
      [] -> pools
      servers -> Map.put(pools, "any", servers)
    end
  end

  defp usable_signing_key do
    with %SigningKey{} = key <- SigningKeys.first_enabled_signing_key(),
         {:ok, pem} <- SigningKeys.decrypt_signing_key(key) do
      {:ok, key, pem}
    else
      _ -> {:error, :service_unavailable}
    end
  end

  defp issue_credentials(application_id, entries, pools, participant_id, exp, signing_key, pem) do
    entries
    |> Enum.reduce_while({:ok, []}, fn entry, {:ok, acc} ->
      case credentials(
             entry,
             pools[entry.country_code],
             application_id,
             participant_id,
             exp,
             signing_key,
             pem
           ) do
        {:ok, credentials} -> {:cont, {:ok, [credentials | acc]}}
        {:error, _} = error -> {:halt, error}
      end
    end)
    |> case do
      {:ok, credentials} -> {:ok, Enum.reverse(credentials)}
      error -> error
    end
  end

  # TODO: encapsulate pool and router logic (in memory DB)
  defp credentials(
         %{key: key, country_code: country_code, stream_type: stream_type},
         pool,
         application_id,
         participant_id,
         exp,
         signing_key,
         pem
       ) do
    server = rendezvous_select(key, pool)

    %{
      room_id: key,
      stream_type: stream_type,
      participant_id: participant_id,
      application_id: application_id,
      host: server.host,
      exp: exp
    }
    |> AuthToken.generate_token(signing_key, pem)
    |> case do
      {:ok, token} ->
        {:ok,
         %{
           key: key,
           country_code: country_code,
           stream_type: stream_type,
           uri: "https://" <> server.host <> "?auth_token=" <> token,
           token: token
         }
         |> maybe_put_cert_hash(server.cert_hash)}

      {:error, error} ->
        Logger.error("Failed to mint the stream join token: #{inspect(error)}")
        {:error, :service_unavailable}
    end
  end

  defp rendezvous_select(key, pool) do
    Enum.max_by(pool, fn server -> :crypto.hash(:sha256, key <> ":" <> server.id) end)
  end

  defp maybe_put_cert_hash(credentials, cert_hash) when cert_hash in [nil, ""], do: credentials

  defp maybe_put_cert_hash(credentials, cert_hash),
    do: Map.put(credentials, :cert_hash, cert_hash)
end
