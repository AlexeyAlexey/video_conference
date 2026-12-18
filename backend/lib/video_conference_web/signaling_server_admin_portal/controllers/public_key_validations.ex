defmodule VideoConferenceWeb.SignalingServerAdminPortal.PublicKeyValidations do
  @moduledoc """
  Validates the `GET /api/signaling-server/public-key` params for
  `PublicKeyController`: `public_key_id` must be present and
  UUID-castable. Returns `:ok` or `{:error, :bad_request}`.
  """

  def validate(%{"public_key_id" => public_key_id}) when is_binary(public_key_id) do
    case Ecto.UUID.cast(public_key_id) do
      {:ok, _uuid} -> :ok
      :error -> {:error, :bad_request}
    end
  end

  def validate(_params), do: {:error, :bad_request}
end
