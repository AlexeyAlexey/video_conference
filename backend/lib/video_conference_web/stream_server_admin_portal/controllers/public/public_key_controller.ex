defmodule VideoConferenceWeb.StreamServerAdminPortal.Public.PublicKeyController do
  @moduledoc """
  Serves signing key public material to remote stream servers.

  Reached at
  `GET /stream-server-admin/api/public/stream-server/public-key` —
  the main router forwards `"/stream-server-admin"` to the portal
  router, which pipes this route through `:api` only: the endpoint is
  unauthenticated and ignores any `X-API-Key` header sent.
  """
  use VideoConferenceWeb, :controller

  alias VideoConference.StreamServerAdminPortal.SigningKeys

  alias VideoConferenceWeb.StreamServerAdminPortal.Public.{
    PublicKeyErrorJSON,
    PublicKeyValidations
  }

  @doc """
  Returns the stored public key material for the enabled, non-deleted
  signing key whose record id is `id` — the `kid` join JWTs carry —
  plus the `algorithm` that tells the stream server which JWT `alg`
  the key enforces.

  `200` — `%{id, key, algorithm}`. `400` missing or malformed `id`,
  `404` the key is unknown, disabled, or deleted.
  """
  def show(conn, params) do
    with :ok <- PublicKeyValidations.validate(params),
         {:ok, key} <- SigningKeys.get_enabled_signing_key(params["id"]) do
      render(conn, :show, key: key)
    else
      {:error, status} -> error(conn, status)
    end
  end

  defp error(conn, error) do
    conn
    |> put_status(PublicKeyErrorJSON.status(error))
    |> put_view(json: PublicKeyErrorJSON)
    |> render(:error, error: error)
  end
end
