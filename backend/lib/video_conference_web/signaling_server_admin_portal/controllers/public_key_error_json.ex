defmodule VideoConferenceWeb.SignalingServerAdminPortal.PublicKeyErrorJSON do
  @moduledoc """
  Renders the `%{errors: %{detail: ...}}` error contract for
  `PublicKeyController` and maps each error to its HTTP status.
  Status atoms (`:unauthorized`, `:bad_request`, `:not_found`) render
  their reason phrase.
  """

  def error(%{error: error}) do
    code = error |> status() |> Plug.Conn.Status.code()
    %{errors: %{detail: Plug.Conn.Status.reason_phrase(code)}}
  end

  def status(status), do: status
end
