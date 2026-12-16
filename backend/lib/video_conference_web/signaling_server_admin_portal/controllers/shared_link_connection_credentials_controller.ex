defmodule VideoConferenceWeb.SignalingServerAdminPortal.Applications.SharedLinkConnectionCredentialsController do
  @moduledoc """
  Issues signaling server connection credentials — a websocket `uri`,
  a `topic`, and a signed join JWT — to an authenticated application
  for one participant of one shared link.

  Reached at
  `POST /signaling-server-admin/api/application/shared-link-connection-credentials` —
  the main router forwards `"/signaling-server-admin"` to the portal
  router, which pipes this route through `:api` and `ApiKeyAuth`, so
  `conn.assigns.api_credential` is already set on arrival.
  """
  use VideoConferenceWeb, :controller

  alias VideoConference.SignalingServerAdminPortal.Applications

  alias VideoConferenceWeb.SignalingServerAdminPortal.Applications.{
    SharedLinkConnectionCredentialsErrorJSON,
    SharedLinkConnectionCredentialsValidations
  }

  @default_token_ttl 3_600

  @doc """
  Returns connection credentials for the requested shared link and
  participant.

  Only `saak_` credentials may call this endpoint; the authenticated
  credential identifies the application, which must be enabled and
  bound to the `shared_link_conference` channel.

  ## Params

    * `country_code` — an ISO alpha-2 code or the `"any"` wildcard,
      matched case-insensitively and normalized to lowercase (`"US"`
      resolves as `"us"`, `"ANY"` as `"any"`). `"any"` resolves against
      every signaling server assigned to the application, including
      servers without a country.
    * `shared_link_id` — a non-empty string of at most 64 characters.
      Embedded verbatim in the `topic` and the JWT claims; it must not
      carry sensitive information.
    * `participant_id` — an integer identifying the joining
      participant.

  ## Response

  `200` — `%{uri, topic, token, country_code}`: `uri` is the selected
  server's socket URL (`<scheme>://<host>/socket`, scheme from the
  configured socket scheme, default `wss`), `topic` is
  `<channel_name>:<application_id>/<shared_link_id>`, `token` is the join JWT, and
  `country_code` echoes the normalized request value. Resolution is
  deterministic — every participant of a shared link lands on the same
  signaling server while the assigned pool is unchanged.

  `422` — the application's channel is not `shared_link_conference`, or
  no assigned server matches the `country_code` (the body names the
  code). `400` malformed body, `401` wrong credential type, `503` no
  usable signing key; a credential on a disabled application is
  rejected by `ApiKeyAuth` with 401 before this endpoint runs.
  """
  def show(conn, params) do
    with {:ok, application} <-
           Applications.authenticated_application(conn.assigns[:api_credential]),
         :ok <- supported_channel(application),
         :ok <- SharedLinkConnectionCredentialsValidations.validate(params),
         {:ok, credentials} <-
           Applications.shared_link_connection_credentials(
             application_id: application.id,
             country_code: params["country_code"],
             shared_link_id: params["shared_link_id"],
             participant_id: params["participant_id"],
             exp: System.system_time(:second) + @default_token_ttl
           ) do
      render(conn, :show, credentials: credentials)
    else
      {:error, :unprocessable_entity, code} -> error(conn, {:unprocessable_entity, code})
      {:error, status} -> error(conn, status)
    end
  end

  defp supported_channel(%{channel_name: "shared_link_conference"}), do: :ok
  defp supported_channel(_application), do: {:error, :unsupported_channel}

  defp error(conn, error) do
    conn
    |> put_status(SharedLinkConnectionCredentialsErrorJSON.status(error))
    |> put_view(json: SharedLinkConnectionCredentialsErrorJSON)
    |> render(:error, error: error)
  end
end
