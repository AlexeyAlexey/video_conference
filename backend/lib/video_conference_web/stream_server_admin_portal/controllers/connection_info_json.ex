defmodule VideoConferenceWeb.StreamServerAdminPortal.Applications.ConnectionInfoJSON do
  @moduledoc """
  Renders the `connection-info` response — one `%{key, country_code,
  url}` entry per requested key, plus `cert_hash` when the selected
  server has one — and the `available-countries` list.
  """

  def show(%{connection_info: entries}) do
    Enum.map(entries, &entry/1)
  end

  def available_countries(%{countries: countries}) do
    Enum.map(countries, &country/1)
  end

  defp country(code), do: %{country_code: code}

  defp entry(%{key: key, country_code: country_code, url: url} = entry) do
    %{key: key, country_code: country_code, url: url}
    |> Map.merge(Map.take(entry, [:cert_hash]))
  end
end
