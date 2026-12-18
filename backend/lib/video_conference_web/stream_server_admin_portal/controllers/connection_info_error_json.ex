defmodule VideoConferenceWeb.StreamServerAdminPortal.Applications.ConnectionInfoErrorJSON do
  @moduledoc """
  Renders the `%{errors: %{detail: ...}}` error contract for
  `ConnectionInfoController` and maps each error to its HTTP status:
  status atoms render their reason phrase.
  """

  def error(%{error: error}) do
    code = error |> status() |> Plug.Conn.Status.code()
    %{errors: %{detail: Plug.Conn.Status.reason_phrase(code)}}
  end

  def status(status), do: status
end
