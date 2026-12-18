defmodule VideoConferenceWeb.StreamServerAdminPortal.Applications.ConnectionCredentialsJSON do
  @moduledoc """
  Renders the `connection-credentials` response — one `%{key,
  country_code, stream_type, uri, token}` entry per requested key,
  plus `cert_hash` when the selected server has one.
  """

  def show(%{credentials: entries}) do
    Enum.map(entries, &entry/1)
  end

  defp entry(
         %{
           key: key,
           country_code: country_code,
           stream_type: stream_type,
           uri: uri,
           token: token
         } = entry
       ) do
    %{
      key: key,
      country_code: country_code,
      stream_type: stream_type,
      uri: uri,
      token: token
    }
    |> Map.merge(Map.take(entry, [:cert_hash]))
  end
end
