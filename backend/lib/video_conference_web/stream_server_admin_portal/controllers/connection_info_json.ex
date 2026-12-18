defmodule VideoConferenceWeb.StreamServerAdminPortal.Applications.ConnectionInfoJSON do
  @moduledoc """
  Renders the `available-countries` list — one
  `%{"country_code" => code}` entry per code.
  """

  def available_countries(%{countries: countries}) do
    Enum.map(countries, &country/1)
  end

  defp country(code), do: %{country_code: code}
end
