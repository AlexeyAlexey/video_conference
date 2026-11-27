defmodule VideoConferenceWeb.StreamServerAdminPortal.Applications.ConnectionInfoValidations do
  @moduledoc """
  Validates the `POST /connection-info` request body for
  `ConnectionInfoController`: `keys` must be a list of 1–4
  `{"key", "country_code"}` maps. Entry values are validated by
  `Applications.ConnectionInfo`, which returns
  `{:error, :bad_request}` for malformed ones. Returns `:ok` or
  `{:error, :bad_request}`.
  """

  @max_keys 4

  def validate(%{"keys" => keys}) when is_list(keys) do
    length = length(keys)

    if length > 0 and length <= @max_keys and Enum.all?(keys, &entry?/1) do
      :ok
    else
      {:error, :bad_request}
    end
  end

  def validate(_params), do: {:error, :bad_request}

  defp entry?(%{"key" => _key, "country_code" => _country_code}), do: true
  defp entry?(_entry), do: false
end
