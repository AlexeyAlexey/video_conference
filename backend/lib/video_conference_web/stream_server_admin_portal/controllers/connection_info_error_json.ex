defmodule VideoConferenceWeb.StreamServerAdminPortal.Applications.ConnectionInfoErrorJSON do
  @moduledoc """
  Renders the `%{errors: %{detail: ...}}` error contract for
  `ConnectionInfoController` and maps each error to its HTTP status:
  `{:unprocessable_entity, country_codes}` renders the `422` payload
  naming the unsatisfiable codes, `:invalid_keys` is a 400, and
  status atoms render their reason phrase.
  """

  def error(%{error: {:unprocessable_entity, country_codes}}) do
    %{
      errors: %{
        detail: "No stream server available",
        country_codes: country_codes
      }
    }
  end

  def error(%{error: error}) do
    code = error |> status() |> Plug.Conn.Status.code()
    %{errors: %{detail: Plug.Conn.Status.reason_phrase(code)}}
  end

  def status({status, _country_codes}), do: status
  def status(:invalid_keys), do: :bad_request
  def status(status), do: status
end
