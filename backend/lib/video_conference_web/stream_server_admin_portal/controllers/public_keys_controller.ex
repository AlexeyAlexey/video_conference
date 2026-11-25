defmodule VideoConferenceWeb.StreamServerAdminPortal.Applications.PublicKeysController do
  @moduledoc """
  Lets an application list and manage its own stream server public
  keys.

  Reached at `/stream-server-admin/api/application/public-keys...` —
  the main router forwards `"/stream-server-admin"` to the portal
  router, which pipes these routes through `:api` and `ApiKeyAuth`, so
  `conn.assigns.api_credential` is already set on arrival. Only `aak_`
  credentials may call these endpoints; a credential on a disabled
  application is rejected by `ApiKeyAuth` with 401 before the action
  runs.
  """
  use VideoConferenceWeb, :controller

  alias VideoConference.StreamServerAdminPortal.Applications
  alias VideoConferenceWeb.StreamServerAdminPortal.Applications.PublicKeysErrorJSON

  @doc """
  Lists the authenticated application's live stream server public
  keys as a JSON array of `%{key_id, key, name, description,
  algorithm, external_id, enabled}` entries.
  """
  def index(conn, _params) do
    case Applications.authenticated_application(conn.assigns[:api_credential]) do
      {:ok, application} ->
        keys = Applications.list_stream_server_public_keys(application.id)
        render(conn, :index, keys: keys)

      {:error, status} ->
        error(conn, status)
    end
  end

  @doc """
  Creates a stream server public key for the authenticated
  application.

  Required params: `public_key`, `algorithm`, `enabled`,
  `external_id`. Optional: `name`, `description`. Idempotent on
  `external_id` — a live key with the same `external_id` returns its
  own `key_id` unchanged.
  """
  def add(conn, params) do
    with {:ok, application} <-
           Applications.authenticated_application(conn.assigns[:api_credential]),
         {:ok, key} <-
           Applications.api_create_stream_server_public_key(application.id, params) do
      render(conn, :key_id, key: key)
    else
      {:error, result} -> error(conn, result)
    end
  end

  @doc """
  Returns the application's key `key_id` as `%{key_id, key, name,
  description, algorithm, external_id, enabled}`.
  """
  def get(conn, %{"key_id" => key_id}) do
    with {:ok, application} <-
           Applications.authenticated_application(conn.assigns[:api_credential]),
         {:ok, key} <- Applications.get_stream_server_public_key(application.id, key_id) do
      render(conn, :get, key: key)
    else
      {:error, result} -> error(conn, result)
    end
  end

  def get(conn, _params), do: missing_params(conn)

  @doc "Enables the application's key `key_id` (idempotent)."
  def enable(conn, %{"key_id" => key_id}) do
    mutate(conn, &Applications.enable_stream_server_public_key(application_id: &1.id, id: key_id))
  end

  def enable(conn, _params), do: missing_params(conn)

  @doc "Disables the application's key `key_id` (idempotent)."
  def disable(conn, %{"key_id" => key_id}) do
    mutate(
      conn,
      &Applications.disable_stream_server_public_key(application_id: &1.id, id: key_id)
    )
  end

  def disable(conn, _params), do: missing_params(conn)

  @doc "Removes the application's key `key_id`."
  def remove(conn, %{"key_id" => key_id}) do
    mutate(conn, &Applications.remove_stream_server_public_key(application_id: &1.id, id: key_id))
  end

  def remove(conn, _params), do: missing_params(conn)

  @doc "Renames the application's key `key_id` to `name`."
  def rename(conn, %{"key_id" => key_id, "name" => name}) do
    mutate(
      conn,
      &Applications.rename_stream_server_public_key(
        application_id: &1.id,
        id: key_id,
        name: name
      )
    )
  end

  def rename(conn, _params), do: missing_params(conn)

  @doc "Sets the description of the application's key `key_id`."
  def change_description(conn, %{"key_id" => key_id, "description" => description}) do
    mutate(
      conn,
      &Applications.edit_stream_server_public_key_description(
        application_id: &1.id,
        id: key_id,
        description: description
      )
    )
  end

  def change_description(conn, _params), do: missing_params(conn)

  defp mutate(conn, fun) do
    with {:ok, application} <-
           Applications.authenticated_application(conn.assigns[:api_credential]),
         {:ok, key} <- fun.(application) do
      render(conn, :key_id, key: key)
    else
      {:error, result} -> error(conn, result)
    end
  end

  defp missing_params(conn) do
    case Applications.authenticated_application(conn.assigns[:api_credential]) do
      {:ok, _application} -> error(conn, :bad_request)
      {:error, status} -> error(conn, status)
    end
  end

  defp error(conn, error) do
    conn
    |> put_status(PublicKeysErrorJSON.status(error))
    |> put_view(json: PublicKeysErrorJSON)
    |> render(:error, error: error)
  end
end
