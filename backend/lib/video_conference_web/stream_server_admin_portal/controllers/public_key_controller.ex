defmodule VideoConferenceWeb.StreamServerAdminPortal.PublicKeyController do
  @moduledoc """
  Serves signing key public material to remote stream servers.

  Reached at `GET /stream-server-admin/api/stream-server/public-key` —
  the main router forwards `"/stream-server-admin"` to the portal
  router, which pipes this route through `:api` and `ApiKeyAuth`, so
  `conn.assigns.api_credential` is already set on arrival.
  """
  use VideoConferenceWeb, :controller

  alias VideoConference.StreamServerAdminPortal.SigningKeys

  @doc """
  Returns the stored public key material for the enabled, non-deleted
  signing key whose record id is `public_key_id` — the `kid` join JWTs
  carry — plus the `algorithm` that tells the stream server which JWT
  `alg` the key enforces.

  Only `ssak_` credentials may call this endpoint; any enabled stream
  server credential may fetch any key's public half.
  """
  def show(conn, params) do
    with {:ok, _api_key} <- stream_server_credential(conn.assigns[:api_credential]),
         {:ok, public_key_id} <- validate_params(params),
         {:ok, key} <- fetch_key(public_key_id) do
      json(conn, %{
        public_key_id: public_key_id,
        key: key.public_key,
        algorithm: key.algorithm
      })
    else
      {:error, status} -> error(conn, status)
    end
  end

  defp stream_server_credential({:stream_server, api_key}), do: {:ok, api_key}
  defp stream_server_credential(_credential), do: {:error, :unauthorized}

  defp validate_params(%{"public_key_id" => public_key_id}) do
    case Ecto.UUID.cast(public_key_id) do
      {:ok, public_key_id} -> {:ok, public_key_id}
      :error -> {:error, :bad_request}
    end
  end

  defp validate_params(_params), do: {:error, :bad_request}

  defp fetch_key(public_key_id), do: SigningKeys.get_enabled_signing_key(public_key_id)

  defp error(conn, status) do
    code = Plug.Conn.Status.code(status)

    conn
    |> put_status(code)
    |> json(%{errors: %{detail: Plug.Conn.Status.reason_phrase(code)}})
  end
end
