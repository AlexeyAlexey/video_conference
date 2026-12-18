defmodule VideoConference.AdminPortal.StreamService do
  @moduledoc """
  The AdminPortal StreamService context.

  Keeps the local registry of remote stream service applications — their
  remote ids, base URLs, and `aak_` API key secrets — that the
  `StreamService.RestAPI` client scope calls the remote stream service
  API on behalf of. Apps cannot be deleted — `enabled` activates or
  deactivates them. Keys are soft-deleted (`deleted_at`) and every write
  is guarded by `lock_version` optimistic locking; deleting a key also
  wipes its stored secret.
  """

  import Ecto.Query, warn: false
  alias VideoConference.Repo

  alias VideoConference.AdminPortal.StreamService.KeyEncryption

  alias VideoConference.AdminPortal.StreamService.{
    StreamServiceApp,
    StreamServiceAppApiKey
  }

  ## Apps

  @doc """
  Returns all stream service apps — including disabled ones — ordered
  by name.

  Options:

    * `:search` — limits the list to apps whose `name` contains the
      given text (case-insensitive substring match). `nil` or `""` lists
      every app.
  """
  def list_apps(opts \\ []) do
    StreamServiceApp
    |> filter_by_search(Keyword.get(opts, :search))
    |> order_by([a], asc: a.name)
    |> Repo.all()
  end

  defp filter_by_search(query, search) when search in [nil, ""], do: query

  defp filter_by_search(query, search) do
    pattern = "%#{search}%"
    from a in query, where: like(a.name, ^pattern)
  end

  @doc """
  Gets a single stream service app — a disabled app is still returned.

  Raises `Ecto.NoResultsError` if the app does not exist.
  """
  def get_app!(id) do
    Repo.one!(from a in StreamServiceApp, where: a.id == ^id)
  end

  @doc """
  Registers a stream service app. `attrs` carries the remote
  application's `id`, a local `name`, and the remote service `host`
  base URL.
  """
  def create_app(attrs \\ %{}) do
    %StreamServiceApp{}
    |> StreamServiceApp.changeset(attrs)
    |> Repo.insert()
  end

  @doc """
  Renames a stream service app.

  Accepts an app id or a loaded `%StreamServiceApp{}`. Passing a loaded
  record writes against its `lock_version`, so a write attempted with a
  stale copy fails on the `lock_version` field.
  """
  def rename_app(app_or_id, name) do
    app_or_id
    |> fetch_app()
    |> StreamServiceApp.name_changeset(%{"name" => name})
    |> Repo.update(stale_error_field: :lock_version)
  end

  @doc """
  Updates a stream service app's host base URL.

  Accepts an app id or a loaded `%StreamServiceApp{}` — see
  `rename_app/2`.
  """
  def edit_app_host(app_or_id, host) do
    app_or_id
    |> fetch_app()
    |> StreamServiceApp.host_changeset(%{"host" => host})
    |> Repo.update(stale_error_field: :lock_version)
  end

  @doc """
  Marks a stream service app as `self` — the record representing this
  deployment. Fails on the `self` field when another app already
  carries the flag.

  Accepts an app id or a loaded `%StreamServiceApp{}` — see
  `rename_app/2`.
  """
  def mark_app_self(app_or_id), do: set_app_self(app_or_id, true)

  @doc """
  Unmarks a stream service app's `self` flag, freeing it for another
  app. Always allowed.

  Accepts an app id or a loaded `%StreamServiceApp{}` — see
  `rename_app/2`.
  """
  def unmark_app_self(app_or_id), do: set_app_self(app_or_id, false)

  defp set_app_self(app_or_id, self) do
    app_or_id
    |> fetch_app()
    |> StreamServiceApp.self_changeset(%{"self" => self})
    |> Repo.update(stale_error_field: :lock_version)
  end

  defp fetch_app(%StreamServiceApp{} = app), do: app
  defp fetch_app(id), do: get_app!(id)

  @doc """
  Enables a stream service app. Apps are created disabled.

  Accepts an app id or a loaded `%StreamServiceApp{}` — see
  `rename_app/2`.
  """
  def enable_app(app_or_id), do: set_app_enabled(app_or_id, true)

  @doc """
  Disables a stream service app. Always allowed.

  Accepts an app id or a loaded `%StreamServiceApp{}` — see
  `rename_app/2`.
  """
  def disable_app(app_or_id), do: set_app_enabled(app_or_id, false)

  defp set_app_enabled(app_or_id, enabled) do
    app_or_id
    |> fetch_app()
    |> StreamServiceApp.enabled_changeset(%{"enabled" => enabled})
    |> Repo.update(stale_error_field: :lock_version)
  end

  @doc """
  Returns an `%Ecto.Changeset{}` for tracking app changes.
  """
  def change_app(%StreamServiceApp{} = app, attrs \\ %{}) do
    StreamServiceApp.changeset(app, attrs)
  end

  ## API keys

  @doc """
  Returns the non-deleted API keys of the given app, ordered by name.
  """
  def list_api_keys(stream_service_app_id) do
    Repo.all(
      from k in StreamServiceAppApiKey,
        where: k.stream_service_app_id == ^stream_service_app_id and is_nil(k.deleted_at),
        order_by: [asc: k.name]
    )
  end

  @doc """
  Gets a single non-deleted API key.

  Raises `Ecto.NoResultsError` if the key does not exist or is deleted.
  """
  def get_api_key!(id) do
    Repo.one!(from k in StreamServiceAppApiKey, where: k.id == ^id and is_nil(k.deleted_at))
  end

  @doc """
  Registers a pasted API key secret for an app. `attrs` carries `name`,
  `api_key` (plaintext), and `stream_service_app_id`; the secret is
  encrypted before it is stored.
  """
  def create_api_key(attrs \\ %{}) do
    %StreamServiceAppApiKey{}
    |> StreamServiceAppApiKey.changeset(attrs)
    |> Repo.insert()
  end

  @doc """
  Renames an API key.

  Accepts a key id or a loaded `%StreamServiceAppApiKey{}` — see
  `rename_app/2`.
  """
  def rename_api_key(key_or_id, name) do
    key_or_id
    |> fetch_api_key()
    |> StreamServiceAppApiKey.name_changeset(%{"name" => name})
    |> Repo.update(stale_error_field: :lock_version)
  end

  @doc """
  Enables an API key. Fails on the `enabled` field when the app already
  has an enabled key.

  Accepts a key id or a loaded `%StreamServiceAppApiKey{}` — see
  `rename_app/2`.
  """
  def enable_api_key(key_or_id), do: set_api_key_enabled(key_or_id, true)

  @doc """
  Disables an API key. Always allowed.

  Accepts a key id or a loaded `%StreamServiceAppApiKey{}` — see
  `rename_app/2`.
  """
  def disable_api_key(key_or_id), do: set_api_key_enabled(key_or_id, false)

  defp set_api_key_enabled(key_or_id, enabled) do
    key_or_id
    |> fetch_api_key()
    |> StreamServiceAppApiKey.enabled_changeset(%{"enabled" => enabled})
    |> Repo.update(stale_error_field: :lock_version)
  end

  defp fetch_api_key(%StreamServiceAppApiKey{} = api_key), do: api_key
  defp fetch_api_key(id), do: get_api_key!(id)

  @doc """
  Returns an `%Ecto.Changeset{}` for tracking API key changes.
  """
  def change_api_key(%StreamServiceAppApiKey{} = api_key, attrs \\ %{}) do
    StreamServiceAppApiKey.changeset(api_key, attrs)
  end

  @doc """
  Soft-deletes an API key: sets `deleted_at` and nulls `api_key` in the
  same write, so the deleted row carries no usable secret.
  """
  def delete_api_key(%StreamServiceAppApiKey{} = api_key) do
    api_key
    |> StreamServiceAppApiKey.delete_changeset(DateTime.utc_now())
    |> Repo.update(stale_error_field: :lock_version)
  end

  @doc """
  Decrypts a stored `api_key` ciphertext, returning `{:ok, plaintext}`
  or `:error`.
  """
  def decrypt_api_key(%StreamServiceAppApiKey{api_key: ciphertext})
      when is_binary(ciphertext) do
    KeyEncryption.decrypt(ciphertext)
  end

  def decrypt_api_key(%StreamServiceAppApiKey{}), do: :error

  @doc """
  Returns the `self` app's remote credential — `{:ok, host,
  decrypted_secret}` of the app marked `self` and its enabled API key,
  for remote stream service calls made on this deployment's own
  behalf. Returns `{:error, :no_self_app}` when no enabled app is
  marked `self`, and `{:error, :no_enabled_api_key}` when it has no
  enabled key or its stored secret fails to decrypt.
  """
  def self_credential do
    enabled_api_key_secret(nil, self_app: true)
  end

  # Single-query variant for the `self` app: the app drives the query
  # and its enabled key is left-joined, so a missing or disabled self
  # app (`:no_self_app`) stays distinguishable from a self app without
  # an enabled key (`:no_enabled_api_key`).
  defp enabled_api_key_secret(_app_id, self_app: true) do
    Repo.one(
      from a in StreamServiceApp,
        left_join: k in assoc(a, :api_keys),
        on: is_nil(k.deleted_at) and k.enabled == true,
        where: a.self == true and a.enabled == true,
        select: {a.host, k}
    )
    |> case do
      nil -> {:error, :no_self_app}
      {_host, nil} -> {:error, :no_enabled_api_key}
      {host, api_key} -> decrypt_credential(host, api_key)
    end
  end

  defp decrypt_credential(host, %StreamServiceAppApiKey{} = api_key) do
    with {:ok, secret} <- decrypt_api_key(api_key) do
      {:ok, host, secret}
    else
      _ -> {:error, :no_enabled_api_key}
    end
  end
end
