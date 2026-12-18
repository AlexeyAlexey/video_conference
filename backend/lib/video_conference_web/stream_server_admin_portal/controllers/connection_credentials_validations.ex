defmodule VideoConferenceWeb.StreamServerAdminPortal.Applications.ConnectionCredentialsValidations do
  @moduledoc """
  Validates the `POST /connection-credentials` request body for
  `ConnectionCredentialsController`: `participant_id` must be an
  integer and `keys` a list of 1–4 `{"key", "country_code",
  "stream_type"}` binary-valued maps. Entry values are validated by
  `Applications.ConnectionCredentials`, which returns
  `{:error, :invalid_keys}` for malformed ones. Returns `:ok` or
  `{:error, :bad_request}`.
  """

  @max_keys 4

  def validate(%{"participant_id" => participant_id, "keys" => keys})
      when is_integer(participant_id) and is_list(keys) do
    length = length(keys)

    if length > 0 and length <= @max_keys and Enum.all?(keys, &entry?/1) do
      :ok
    else
      {:error, :bad_request}
    end
  end

  def validate(_params), do: {:error, :bad_request}

  defp entry?(%{
         "key" => key,
         "country_code" => country_code,
         "stream_type" => stream_type
       })
       when is_binary(key) and is_binary(country_code) and is_binary(stream_type),
       do: true

  defp entry?(_entry), do: false
end
