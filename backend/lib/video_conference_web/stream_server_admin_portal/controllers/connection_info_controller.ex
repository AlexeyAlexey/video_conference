defmodule VideoConferenceWeb.StreamServerAdminPortal.Applications.ConnectionInfoController do
  @moduledoc """
  Resolves an application's requested `{key, country_code}` entries to
  stream server connection info.

  Reached at `POST /stream-server-admin/api/application/connection-info` —
  the main router forwards `"/stream-server-admin"` to the portal
  router, which pipes this route through `:api` and `ApiKeyAuth`, so
  `conn.assigns.api_credential` is already set on arrival.
  """
  use VideoConferenceWeb, :controller

  alias VideoConference.StreamServerAdminPortal.Applications

  alias VideoConferenceWeb.StreamServerAdminPortal.Applications.{
    ConnectionInfoErrorJSON,
    ConnectionInfoValidations
  }

  @doc """
  Returns connection info for each requested `keys` entry.

  Only `aak_` credentials may call this endpoint; the authenticated
  credential identifies the application, which must be enabled.

  ## Params

    * `keys` — required JSON list of `1..4` entries, each a
      `{"key", "country_code"}` object. `key` is a non-empty string,
      unique within the request; `country_code` is an ISO alpha-2
      code or the `"any"` wildcard, matched case-insensitively
      (`"US"` resolves as `"us"`, `"ANY"` as `"any"`). `"any"`
      resolves against every stream server assigned to the
      application, including servers without a country.

  ## Response

  `200` — a JSON array with one `%{key, country_code, url,
  cert_hash?}` entry per requested `keys` element, in request order.
  Each entry echoes its `key` and resolves deterministically — the
  same `(application, key)` resolves to the same server while the
  assigned pool is unchanged.

  `422` — `%{errors: %{detail, country_codes}}` naming the codes with
  no assigned server. `400` malformed body, `401` wrong credential
  type; a credential on a disabled application is rejected by
  `ApiKeyAuth` with 401 before this endpoint runs.
  """
  def show(conn, params) do
    with {:ok, application} <-
           Applications.authenticated_application(conn.assigns[:api_credential]),
         :ok <- ConnectionInfoValidations.validate(params),
         {:ok, connection_info} <-
           Applications.connection_info(
             application_id: application.id,
             keys: params["keys"]
           ) do
      render(conn, :show, connection_info: connection_info)
    else
      {:error, :unprocessable_entity, codes} -> error(conn, {:unprocessable_entity, codes})
      {:error, status} -> error(conn, status)
    end
  end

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
