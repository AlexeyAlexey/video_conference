defmodule VideoConference.StreamServerAdminPortal.Applications.ConnectionInfo do
  @moduledoc """
  Resolves an application's stream server connection info — the `url`
  (`"https://" <> host`) and `cert_hash` (when stored) of the stream
  server rendezvous-selected per `key` over the application's assigned
  pool in the entry's country — or, for the `"any"` wildcard, over the
  whole assigned pool — via `Applications.stream_servers/1`.
  """

  alias VideoConference.StreamServerAdminPortal.Applications

  @country_code_pattern ~r/^[a-z]{2}$/i

  @doc """
  Resolves `keys` — a list of `{"key", "country_code"}` entries (atom-
  or string-keyed maps) — to a list of `%{key:, country_code:, url:,
  cert_hash?:}` entries, one per requested entry in request order.
  Country codes are normalized to the stored lowercase format, so
  `"US"` resolves as `"us"` and `"ANY"` as `"any"`.

  Each entry's server is selected statelessly by rendezvous (HRW)
  hashing `key <> ":" <> server.id` over the entry's country pool —
  or, for the `"any"` wildcard, over every stream server assigned to
  the application including servers without a `country` — and taking
  the highest-ranked server; the same `(application, key, country,
  pool)` always yields the same server, and `load` does not
  participate.

  Every entry's `key` must be a non-empty string and `country_code`
  an ISO alpha-2 code or the `"any"` wildcard (matched
  case-insensitively); a malformed entry returns
  `{:error, :invalid_keys}`.

  Returns `{:error, :unprocessable_entity, codes}` naming the unique
  normalized codes whose country has no assigned server. `"any"` is
  unsatisfiable only when the application has no assigned servers at
  all.
  """
  def execute(application_id: application_id, keys: keys) when is_list(keys) do
    with {:ok, entries} <- convert(keys),
         :ok <- validate(entries) do
      resolve(application_id, entries)
    end
  end

  defp convert(keys) do
    {:ok, Enum.map(keys, &entry/1)}
  end

  defp entry(%{"key" => key, "country_code" => country_code}),
    do: entry(%{key: key, country_code: country_code})

  defp entry(%{key: key, country_code: country_code})
       when is_binary(country_code),
       do: %{key: key, country_code: String.downcase(country_code)}

  defp entry(entry) when is_map(entry), do: Map.take(entry, [:key, :country_code])
  defp entry(_entry), do: %{}

  defp validate(entries) do
    if Enum.all?(entries, &valid_entry?/1) do
      :ok
    else
      {:error, :invalid_keys}
    end
  end

  defp valid_entry?(%{key: key, country_code: country_code})
       when is_binary(key) and is_binary(country_code) do
    key != "" and
      (country_code == "any" or Regex.match?(@country_code_pattern, country_code))
  end

  defp valid_entry?(_entry), do: false

  defp resolve(application_id, entries) do
    codes = entries |> Enum.map(& &1.country_code) |> Enum.uniq()

    pools =
      Applications.stream_servers(
        application_id: application_id,
        country_codes: pool_codes(codes)
      )
      |> put_any_pool("any" in codes)

    unsatisfiable = for code <- codes, not Map.has_key?(pools, code), do: code

    if unsatisfiable == [] do
      {:ok, Enum.map(entries, &connection_info(&1, pools[&1.country_code]))}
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

  # TODO: encapsulate pool and router logic (in memory DB)
  defp connection_info(%{key: key, country_code: country_code}, pool) do
    server = rendezvous_select(key, pool)

    %{key: key, country_code: country_code, url: "https://" <> server.host}
    |> maybe_put_cert_hash(server.cert_hash)
  end

  defp rendezvous_select(key, pool) do
    Enum.max_by(pool, fn server -> :crypto.hash(:sha256, key <> ":" <> server.id) end)
  end

  defp maybe_put_cert_hash(info, cert_hash) when cert_hash in [nil, ""], do: info
  defp maybe_put_cert_hash(info, cert_hash), do: Map.put(info, :cert_hash, cert_hash)
end
