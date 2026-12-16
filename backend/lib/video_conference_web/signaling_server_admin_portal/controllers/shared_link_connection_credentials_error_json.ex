defmodule VideoConferenceWeb.SignalingServerAdminPortal.Applications.SharedLinkConnectionCredentialsErrorJSON do
  @moduledoc """
  Renders the `%{errors: %{detail: ...}}` error contract for
  `SharedLinkConnectionCredentialsController` and maps each error to its HTTP
  status: `{:unprocessable_entity, country_code}` renders the `422`
  payload naming the unsatisfiable code, `:unsupported_channel` is a
  `422`, `:invalid_params` is a `400`, and status atoms render their
  reason phrase.
  """

  def error(%{error: {:unprocessable_entity, country_code}}) do
    %{
      errors: %{
        detail: "No signaling server available in \"#{country_code}\"",
        country_code: country_code
      }
    }
  end

  def error(%{error: :unsupported_channel}) do
    %{errors: %{detail: "Unsupported channel"}}
  end

  def error(%{error: error}) do
    code = error |> status() |> Plug.Conn.Status.code()
    %{errors: %{detail: Plug.Conn.Status.reason_phrase(code)}}
  end

  def status({status, _country_code}), do: status
  def status(:unsupported_channel), do: :unprocessable_entity
  def status(:invalid_params), do: :bad_request
  def status(status), do: status
end
