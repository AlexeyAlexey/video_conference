defmodule VideoConferenceWeb.StreamServerAdminPortal.Applications.ConnectionInfoController do
  @moduledoc """
  Serves the `available-countries` endpoint for applications.

  Reached at `GET /stream-server-admin/api/application/available-countries` —
  the main router forwards `"/stream-server-admin"` to the portal
  router, which pipes this route through `:api` and `ApiKeyAuth`, so
  `conn.assigns.api_credential` is already set on arrival.
  """
  use VideoConferenceWeb, :controller

  alias VideoConference.StreamServerAdminPortal.Applications

  alias VideoConferenceWeb.StreamServerAdminPortal.Applications.ConnectionInfoErrorJSON

  @doc """
  Returns the country codes the application has assigned servers for.

  Only `aak_` credentials may call this endpoint; the authenticated
  credential identifies the application, which must be enabled.

  ## Response

  `200` — a JSON array of `%{"country_code" => code}` entries for the
  ISO alpha-2 `country` codes of the application's assigned stream
  servers, deduplicated, sorted alphabetically, and excluding servers
  without a country. `[]` when the application has no qualifying
  assignments. `401` wrong
  credential type; a credential on a disabled application is rejected
  by `ApiKeyAuth` with 401 before this endpoint runs.
  """
  def available_countries(conn, _params) do
    case Applications.authenticated_application(conn.assigns[:api_credential]) do
      {:ok, application} ->
        render(conn, :available_countries,
          countries: Applications.available_countries(application_id: application.id)
        )

      {:error, status} ->
        error(conn, status)
    end
  end

  defp error(conn, error) do
    conn
    |> put_status(ConnectionInfoErrorJSON.status(error))
    |> put_view(json: ConnectionInfoErrorJSON)
    |> render(:error, error: error)
  end
end
