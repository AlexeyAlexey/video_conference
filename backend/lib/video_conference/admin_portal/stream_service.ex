defmodule VideoConference.AdminPortal.StreamService do
  @moduledoc """
  The AdminPortal StreamService context.

  Keeps the local registry of remote stream service applications — their
  remote ids, base URLs, and `aak_` API key secrets — that the
  `StreamService.RestAPI` client scope calls the remote stream service
  API on behalf of. Apps and keys are soft-deleted (`deleted_at`) and
  guarded by `lock_version` optimistic locking; deleting a record also
  wipes stored secrets.
  """

  import Ecto.Query, warn: false
  alias Ecto.Multi
  alias VideoConference.Repo

  alias VideoConference.AdminPortal.StreamService.KeyEncryption

  alias VideoConference.AdminPortal.StreamService.{
    StreamServiceApp,
    StreamServiceAppApiKey,
    StreamServiceSigningKey
  }

  ## Apps

  @doc """
  Returns all non-deleted stream service apps, ordered by name.

  Options:

    * `:search` — limits the list to apps whose `name` contains the
      given text (case-insensitive substring match). `nil` or `""` lists
      every app.
  """
  def list_apps(opts \\ []) do
    StreamServiceApp
    |> not_deleted()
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
  Gets a single non-deleted stream service app.

  Raises `Ecto.NoResultsError` if the app does not exist or is deleted.
  """
  def get_app!(id) do
    Repo.one!(from a in StreamServiceApp, where: a.id == ^id and is_nil(a.deleted_at))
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

  defp fetch_app(%StreamServiceApp{} = app), do: app
  defp fetch_app(id), do: get_app!(id)

  @doc """
  Returns an `%Ecto.Changeset{}` for tracking app changes.
  """
  def change_app(%StreamServiceApp{} = app, attrs \\ %{}) do
    StreamServiceApp.changeset(app, attrs)
  end

  @doc """
  Soft-deletes a stream service app and cascades: all of its API keys
  are soft-deleted and their `api_key` secrets nulled in the same
  transaction.
  """
  def delete_app(%StreamServiceApp{} = app) do
    now = DateTime.utc_now()

    Multi.new()
    |> Multi.update(
      :app,
      StreamServiceApp.delete_changeset(app, now),
      stale_error_field: :lock_version
    )
    |> Multi.update_all(
      :api_keys,
      from(k in StreamServiceAppApiKey,
        where: k.stream_service_app_id == ^app.id and is_nil(k.deleted_at)
      ),
      set: [deleted_at: now, api_key: nil],
      inc: [lock_version: 1]
    )
    |> Multi.update_all(
      :signing_keys,
      from(k in StreamServiceSigningKey,
        where: k.stream_service_app_id == ^app.id and is_nil(k.deleted_at)
      ),
      set: [deleted_at: now, private_key: nil],
      inc: [lock_version: 1]
    )
    |> Repo.transaction()
    |> case do
      {:ok, %{app: app}} -> {:ok, app}
      {:error, :app, %Ecto.Changeset{} = changeset, _changes} -> {:error, changeset}
    end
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

  ## Signing keys

  @doc """
  Returns the non-deleted signing keys of the given app, ordered by name.
  """
  def list_signing_keys(stream_service_app_id) do
    Repo.all(
      from k in StreamServiceSigningKey,
        where: k.stream_service_app_id == ^stream_service_app_id and is_nil(k.deleted_at),
        order_by: [asc: k.name]
    )
  end

  @doc """
  Gets a single non-deleted signing key.

  Raises `Ecto.NoResultsError` if the key does not exist or is deleted.
  """
  def get_signing_key!(id) do
    Repo.one!(from k in StreamServiceSigningKey, where: k.id == ^id and is_nil(k.deleted_at))
  end

  @doc """
  Registers a pasted signing key pair for an app. `attrs` carries `name`,
  `algorithm`, `public_key`, `private_key` (plaintext — encrypted before
  it is stored), optional `key_id` and `enabled`, and
  `stream_service_app_id`. A key submitted without `key_id` is created
  disabled.
  """
  def create_signing_key(attrs \\ %{}) do
    %StreamServiceSigningKey{}
    |> StreamServiceSigningKey.changeset(attrs)
    |> Repo.insert()
  end

  @doc """
  Generates a key pair for the given supported algorithm via JOSE and
  returns `{public_pem, private_pem}`.
  """
  def generate_key_pair(algorithm) do
    jwk = JOSE.JWK.generate_key(StreamServiceSigningKey.jose_key_params(algorithm))
    {_jwk, public_pem} = JOSE.JWK.to_public(jwk) |> JOSE.JWK.to_pem()
    {_jwk, private_pem} = JOSE.JWK.to_pem(jwk)
    {public_pem, private_pem}
  end

  @doc """
  Generates a signing key pair server-side for the algorithm in `attrs`
  (default `RS256`) and registers it for the app. On success returns
  `{:ok, key, public_pem}` — the PEM is the same `public_key` stored on
  the record, returned separately so the caller can display it once.
  The plaintext private key only exists transiently inside this call.
  """
  def generate_signing_key(attrs \\ %{}) do
    attrs = Map.new(attrs, fn {k, v} -> {to_string(k), v} end)
    algorithm = Map.get(attrs, "algorithm") || "RS256"

    if algorithm in StreamServiceSigningKey.supported_algorithms() do
      {public_pem, private_pem} = generate_key_pair(algorithm)

      attrs
      |> Map.merge(%{"public_key" => public_pem, "private_key" => private_pem})
      |> create_signing_key()
      |> case do
        {:ok, key} ->
          {:ok, key, public_pem}

        {:error, %Ecto.Changeset{} = changeset} ->
          {:error, Ecto.Changeset.delete_change(changeset, :private_key)}
      end
    else
      {:error, StreamServiceSigningKey.changeset(%StreamServiceSigningKey{}, attrs)}
    end
  end

  @doc """
  Renames a signing key.

  Accepts a key id or a loaded `%StreamServiceSigningKey{}` — see
  `rename_app/2`.
  """
  def rename_signing_key(key_or_id, name) do
    key_or_id
    |> fetch_signing_key()
    |> StreamServiceSigningKey.name_changeset(%{"name" => name})
    |> Repo.update(stale_error_field: :lock_version)
  end

  @doc """
  Edits a signing key's `key_id` (the JWT `kid`). Clearing it on an
  enabled key disables the key.

  Accepts a key id or a loaded `%StreamServiceSigningKey{}` — see
  `rename_app/2`.
  """
  def edit_signing_key_id(key_or_id, key_id) do
    key_or_id
    |> fetch_signing_key()
    |> StreamServiceSigningKey.key_id_changeset(%{"key_id" => key_id})
    |> Repo.update(stale_error_field: :lock_version)
  end

  @doc """
  Enables a signing key. Fails on the `key_id` field when the key has no
  `key_id` set.

  Accepts a key id or a loaded `%StreamServiceSigningKey{}` — see
  `rename_app/2`.
  """
  def enable_signing_key(key_or_id), do: set_signing_key_enabled(key_or_id, true)

  @doc """
  Disables a signing key. Always allowed.

  Accepts a key id or a loaded `%StreamServiceSigningKey{}` — see
  `rename_app/2`.
  """
  def disable_signing_key(key_or_id), do: set_signing_key_enabled(key_or_id, false)

  defp set_signing_key_enabled(key_or_id, enabled) do
    key_or_id
    |> fetch_signing_key()
    |> StreamServiceSigningKey.enabled_changeset(%{"enabled" => enabled})
    |> Repo.update(stale_error_field: :lock_version)
  end

  @doc """
  Returns an `%Ecto.Changeset{}` for tracking signing key changes.
  """
  def change_signing_key(%StreamServiceSigningKey{} = key, attrs \\ %{}) do
    StreamServiceSigningKey.changeset(key, attrs)
  end

  @doc """
  Soft-deletes a signing key: sets `deleted_at` and nulls `private_key`
  in the same write, so the deleted row carries no usable secret.
  """
  def delete_signing_key(%StreamServiceSigningKey{} = key) do
    key
    |> StreamServiceSigningKey.delete_changeset(DateTime.utc_now())
    |> Repo.update(stale_error_field: :lock_version)
  end

  defp fetch_signing_key(%StreamServiceSigningKey{} = key), do: key
  defp fetch_signing_key(id), do: get_signing_key!(id)

  defp not_deleted(query), do: from(r in query, where: is_nil(r.deleted_at))
end
