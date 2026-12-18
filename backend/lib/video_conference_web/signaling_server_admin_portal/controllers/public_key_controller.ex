defmodule VideoConferenceWeb.SignalingServerAdminPortal.PublicKeyController do
  @moduledoc """
  Serves signing key public material to remote signaling servers.

  Reached at `GET /signaling-server-admin/api/signaling-server/public-key` —
  the main router forwards `"/signaling-server-admin"` to the portal
  router, which pipes this route through `:api` and `ApiKeyAuth`, so
  `conn.assigns.api_credential` is already set on arrival.
  """
  use VideoConferenceWeb, :controller

  alias VideoConference.SignalingServerAdminPortal.SigningKeys

  alias VideoConferenceWeb.SignalingServerAdminPortal.{
    PublicKeyErrorJSON,
    PublicKeyValidations
  }

  @doc """
  Returns the stored public key material for the enabled, non-deleted
  signing key whose record id is `public_key_id` — the `kid` join JWTs
  carry — plus the `algorithm` that tells the signaling server which
  JWT `alg` the key enforces.

  Only `sigak_` credentials may call this endpoint; any enabled
  signaling server credential may fetch any key's public half.

  `200` — `%{public_key_id, key, algorithm}`. `400` missing or
  malformed `public_key_id`, `401` wrong credential type, `404` the
  key is unknown, disabled, or deleted; a missing, invalid, or
  disabled credential is rejected by `ApiKeyAuth` with 401 before
  this endpoint runs.
  """
  def show(conn, params) do
    with {:ok, _api_key} <- signaling_server_credential(conn.assigns[:api_credential]),
         :ok <- PublicKeyValidations.validate(params),
         {:ok, key} <- SigningKeys.get_enabled_signing_key(params["public_key_id"]) do
      render(conn, :show, key: key)
    else
      {:error, status} -> error(conn, status)
    end
  end

  defp signaling_server_credential({:signaling_server, api_key}), do: {:ok, api_key}
  defp signaling_server_credential(_credential), do: {:error, :unauthorized}

  defp error(conn, error) do
    conn
    |> put_status(PublicKeyErrorJSON.status(error))
    |> put_view(json: PublicKeyErrorJSON)
    |> render(:error, error: error)
  end
end
