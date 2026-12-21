defmodule VideoConferenceWeb.SignalingServerAdminPortal.Public.PublicKeyValidations do
  @moduledoc """
  Validates the `GET /api/public/signaling-server/public-key` params
  for `PublicKeyController`: `id` must be present and UUID-castable.
  Returns `:ok` or `{:error, :bad_request}`.
  """

  def validate(%{"id" => id}) when is_binary(id) do
    case Ecto.UUID.cast(id) do
      {:ok, _uuid} -> :ok
      :error -> {:error, :bad_request}
    end
  end

  def validate(_params), do: {:error, :bad_request}
end
