defmodule VideoConferenceWeb.StreamServerAdminPortal.Applications.ConnectionCredentialsController do
  @moduledoc """
  Issues stream server connection credentials — a connect-ready `uri`,
  the `cert_hash` (when stored), and a signed join JWT — to an
  authenticated application per requested `{key, country_code,
  stream_type}` entry.

  Reached at
  `POST /stream-server-admin/api/application/connection-credentials` —
  the main router forwards `"/stream-server-admin"` to the portal
  router, which pipes this route through `:api` and `ApiKeyAuth`, so
  `conn.assigns.api_credential` is already set on arrival.
  """
  use VideoConferenceWeb, :controller

  alias VideoConference.StreamServerAdminPortal.Applications

  alias VideoConferenceWeb.StreamServerAdminPortal.Applications.{
    ConnectionCredentialsErrorJSON,
    ConnectionCredentialsValidations
  }

  @default_token_ttl 7_200

  @doc """
  Returns connection credentials for each requested `keys` entry.

  Only `aak_` credentials may call this endpoint; the authenticated
  credential identifies the application, which must be enabled.

  ## Params

    * `participant_id` — required integer identifying the joining
      participant; carried verbatim in every token's `participant_id`
      claim.
    * `keys` — required JSON list of `1..4` entries, each a
      `{"key", "country_code", "stream_type"}` object. `key` is a
      non-empty string of at most 64 characters embedded verbatim in
      the entry's JWT `room_id` claim — it must not carry sensitive
      information. `country_code` is an ISO alpha-2 code or the `"any"`
      wildcard, matched case-insensitively (`"US"` resolves as `"us"`,
      `"ANY"` as `"any"`); `"any"` resolves against every stream server
      assigned to the application, including servers without a country.
      `stream_type` is one of `"video"`, `"audio"`, `"any"`.

  ## Response

  `200` — a JSON array with one `%{key, country_code, stream_type,
  uri, cert_hash?, token}` entry per requested `keys` element, in
  request order. `uri` is the connect-ready address `"https://" <>
  host <> "?auth_token=" <> token` and `token` is the bare join JWT —
  signed by the portal's first enabled, non-deleted signing key
  (`kid` = the key's record id) with `room_id` = `key`, `stream_type`,
  `participant_id`, `application_id`, `host`, and `exp` claims. Each
  entry resolves deterministically — the same `(application, key,
  country)` resolves to the same server while the assigned pool is
  unchanged.

  `422` — `%{errors: %{detail, country_codes}}` naming the codes with
  no assigned server. `400` malformed body, `401` wrong credential
  type, `503` no usable signing key; a credential on a disabled
  application is rejected by `ApiKeyAuth` with 401 before this
  endpoint runs.
  """
  def show(conn, params) do
    with {:ok, application} <-
           Applications.authenticated_application(conn.assigns[:api_credential]),
         :ok <- ConnectionCredentialsValidations.validate(params),
         {:ok, credentials} <-
           Applications.connection_credentials(
             application_id: application.id,
             keys: params["keys"],
             participant_id: params["participant_id"],
             exp: System.system_time(:second) + @default_token_ttl
           ) do
      render(conn, :show, credentials: credentials)
    else
      {:error, :unprocessable_entity, codes} -> error(conn, {:unprocessable_entity, codes})
      {:error, status} -> error(conn, status)
    end
  end

  defp error(conn, error) do
    conn
    |> put_status(ConnectionCredentialsErrorJSON.status(error))
    |> put_view(json: ConnectionCredentialsErrorJSON)
    |> render(:error, error: error)
  end
end
