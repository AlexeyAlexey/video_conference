defmodule VideoConference.AdminPortal.SignalingServices do
  @moduledoc """
  The AdminPortal SignalingServices context.

  Keeps the local registry of remote signaling service applications —
  their remote ids, base URLs, `saak_` API key secrets, and channel
  bindings (`channel_name`, chosen at creation and immutable
  afterwards). `self` marks the app representing this deployment per
  channel — at most one per `channel_name`. Apps cannot be deleted —
  `enabled` activates or deactivates them. Keys are soft-deleted
  (`deleted_at`) and every write is guarded by `lock_version`
  optimistic locking; deleting a key also wipes its stored secret.
  """

  import Ecto.Query, warn: false
  alias VideoConference.Repo

  alias VideoConference.AdminPortal.SignalingServices.KeyEncryption

  alias VideoConference.AdminPortal.SignalingServices.{
    SignalingServiceApp,
    SignalingServiceAppApiKey
  }

  @doc """
  Returns the channel names an app's `channel_name` may take.
  """
  def channel_names, do: SignalingServiceApp.channel_names()

  @doc """
  Returns all signaling service apps — including disabled ones — ordered
  by name.

  Options:

    * `:search` — limits the list to apps whose `name` contains the
      given text (case-insensitive substring match). `nil` or `""` lists
      every app.
  """
  def list_apps(opts \\ []) do
    SignalingServiceApp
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
  Gets a single signaling service app — a disabled app is still
  returned.

  Raises `Ecto.NoResultsError` if the app does not exist.
  """
  def get_app!(id) do
    Repo.one!(from a in SignalingServiceApp, where: a.id == ^id)
  end

  @doc """
  Registers a signaling service app. `attrs` carries the remote
  application's `id`, a local `name`, the remote service `host` base
  URL, a `channel_name` from `channel_names/0`, and an optional
  `description`.
  """
  def create_app(attrs \\ %{}) do
    %SignalingServiceApp{}
    |> SignalingServiceApp.changeset(attrs)
    |> Repo.insert()
  end

  @doc """
  Renames a signaling service app.

  Accepts an app id or a loaded `%SignalingServiceApp{}`. Passing a
  loaded record writes against its `lock_version`, so a write attempted
  with a stale copy fails on the `lock_version` field.
  """
  def rename_app(app_or_id, name) do
    app_or_id
    |> fetch_app()
    |> SignalingServiceApp.name_changeset(%{"name" => name})
    |> Repo.update(stale_error_field: :lock_version)
  end

  @doc """
  Updates a signaling service app's description.

  Accepts an app id or a loaded `%SignalingServiceApp{}` — see
  `rename_app/2`.
  """
  def edit_app_description(app_or_id, description) do
    app_or_id
    |> fetch_app()
    |> SignalingServiceApp.description_changeset(%{"description" => description})
    |> Repo.update(stale_error_field: :lock_version)
  end

  @doc """
  Updates a signaling service app's host base URL.

  Accepts an app id or a loaded `%SignalingServiceApp{}` — see
  `rename_app/2`.
  """
  def edit_app_host(app_or_id, host) do
    app_or_id
    |> fetch_app()
    |> SignalingServiceApp.host_changeset(%{"host" => host})
    |> Repo.update(stale_error_field: :lock_version)
  end

  @doc """
  Marks a signaling service app as `self` — the record representing
  this deployment on the app's channel. Fails on the `self` field when
  another app on the same `channel_name` already carries the flag.

  Accepts an app id or a loaded `%SignalingServiceApp{}` — see
  `rename_app/2`.
  """
  def mark_app_self(app_or_id), do: set_app_self(app_or_id, true)

  @doc """
  Unmarks a signaling service app's `self` flag, freeing it for another
  app on the channel. Always allowed.

  Accepts an app id or a loaded `%SignalingServiceApp{}` — see
  `rename_app/2`.
  """
  def unmark_app_self(app_or_id), do: set_app_self(app_or_id, false)

  defp set_app_self(app_or_id, self) do
    app_or_id
    |> fetch_app()
    |> SignalingServiceApp.self_changeset(%{"self" => self})
    |> Repo.update(stale_error_field: :lock_version)
  end

  defp fetch_app(%SignalingServiceApp{} = app), do: app
  defp fetch_app(id), do: get_app!(id)

  @doc """
  Enables a signaling service app. Apps are created disabled.

  Accepts an app id or a loaded `%SignalingServiceApp{}` — see
  `rename_app/2`.
  """
  def enable_app(app_or_id), do: set_app_enabled(app_or_id, true)

  @doc """
  Disables a signaling service app. Always allowed.

  Accepts an app id or a loaded `%SignalingServiceApp{}` — see
  `rename_app/2`.
  """
  def disable_app(app_or_id), do: set_app_enabled(app_or_id, false)

  defp set_app_enabled(app_or_id, enabled) do
    app_or_id
    |> fetch_app()
    |> SignalingServiceApp.enabled_changeset(%{"enabled" => enabled})
    |> Repo.update(stale_error_field: :lock_version)
  end

  @doc """
  Returns an `%Ecto.Changeset{}` for tracking app changes.
  """
  def change_app(%SignalingServiceApp{} = app, attrs \\ %{}) do
    SignalingServiceApp.changeset(app, attrs)
  end

  ## API keys

  @doc """
  Returns the non-deleted API keys of the given app, ordered by name.
  """
  def list_api_keys(signaling_service_app_id) do
    Repo.all(
      from k in SignalingServiceAppApiKey,
        where:
          k.signaling_service_app_id == ^signaling_service_app_id and
            is_nil(k.deleted_at),
        order_by: [asc: k.name]
    )
  end

  @doc """
  Gets a single non-deleted API key.

  Raises `Ecto.NoResultsError` if the key does not exist or is deleted.
  """
  def get_api_key!(id) do
    Repo.one!(
      from k in SignalingServiceAppApiKey,
        where: k.id == ^id and is_nil(k.deleted_at)
    )
  end

  @doc """
  Registers a pasted API key secret for an app. `attrs` carries `name`,
  `api_key` (plaintext), and `signaling_service_app_id`; the secret is
  encrypted before it is stored.
  """
  def create_api_key(attrs \\ %{}) do
    %SignalingServiceAppApiKey{}
    |> SignalingServiceAppApiKey.changeset(attrs)
    |> Repo.insert()
  end

  @doc """
  Renames an API key.

  Accepts a key id or a loaded `%SignalingServiceAppApiKey{}` — see
  `rename_app/2`.
  """
  def rename_api_key(key_or_id, name) do
    key_or_id
    |> fetch_api_key()
    |> SignalingServiceAppApiKey.name_changeset(%{"name" => name})
    |> Repo.update(stale_error_field: :lock_version)
  end

  @doc """
  Enables an API key. Fails on the `enabled` field when the app already
  has an enabled key.

  Accepts a key id or a loaded `%SignalingServiceAppApiKey{}` — see
  `rename_app/2`.
  """
  def enable_api_key(key_or_id), do: set_api_key_enabled(key_or_id, true)

  @doc """
  Disables an API key. Always allowed.

  Accepts a key id or a loaded `%SignalingServiceAppApiKey{}` — see
  `rename_app/2`.
  """
  def disable_api_key(key_or_id), do: set_api_key_enabled(key_or_id, false)

  defp set_api_key_enabled(key_or_id, enabled) do
    key_or_id
    |> fetch_api_key()
    |> SignalingServiceAppApiKey.enabled_changeset(%{"enabled" => enabled})
    |> Repo.update(stale_error_field: :lock_version)
  end

  defp fetch_api_key(%SignalingServiceAppApiKey{} = api_key), do: api_key
  defp fetch_api_key(id), do: get_api_key!(id)

  @doc """
  Returns an `%Ecto.Changeset{}` for tracking API key changes.
  """
  def change_api_key(%SignalingServiceAppApiKey{} = api_key, attrs \\ %{}) do
    SignalingServiceAppApiKey.changeset(api_key, attrs)
  end

  @doc """
  Soft-deletes an API key: sets `deleted_at` and nulls `api_key` in the
  same write, so the deleted row carries no usable secret.
  """
  def delete_api_key(%SignalingServiceAppApiKey{} = api_key) do
    api_key
    |> SignalingServiceAppApiKey.delete_changeset(DateTime.utc_now())
    |> Repo.update(stale_error_field: :lock_version)
  end

  @doc """
  Decrypts a stored `api_key` ciphertext, returning `{:ok, plaintext}`
  or `:error`.
  """
  def decrypt_api_key(%SignalingServiceAppApiKey{api_key: ciphertext})
      when is_binary(ciphertext) do
    KeyEncryption.decrypt(ciphertext)
  end

  def decrypt_api_key(%SignalingServiceAppApiKey{}), do: :error

  @doc """
  Returns whether the app has a live enabled API key — the credential
  used for remote signaling service calls on the app's behalf. A
  disabled app reports false even when it holds an enabled key.
  """
  def has_enabled_api_key?(signaling_service_app_id) do
    Repo.exists?(
      from k in SignalingServiceAppApiKey,
        join: a in assoc(k, :signaling_service_app),
        where:
          k.signaling_service_app_id == ^signaling_service_app_id and
            is_nil(k.deleted_at) and
            k.enabled == true and a.enabled == true
    )
  end

  @doc """
  Returns the `self` app's remote credential on the given channel —
  `{:ok, host, decrypted_secret}` of the enabled app marked `self` on
  `channel_name` and its enabled API key, for remote signaling service
  calls made on this deployment's own behalf. Returns `{:error,
  :no_self_app}` when no enabled app on the channel is marked `self`,
  and `{:error, :no_enabled_api_key}` when it has no enabled key or its
  stored secret fails to decrypt.
  """
  def self_credential(channel_name) do
    Repo.one(
      from a in SignalingServiceApp,
        left_join: k in assoc(a, :api_keys),
        on: is_nil(k.deleted_at) and k.enabled == true,
        where:
          a.self == true and a.enabled == true and
            a.channel_name == ^channel_name,
        select: {a.host, k}
    )
    |> case do
      nil -> {:error, :no_self_app}
      {_host, nil} -> {:error, :no_enabled_api_key}
      {host, api_key} -> decrypt_credential(host, api_key)
    end
  end

  defp decrypt_credential(host, %SignalingServiceAppApiKey{} = api_key) do
    with {:ok, secret} <- decrypt_api_key(api_key) do
      {:ok, host, secret}
    else
      _ -> {:error, :no_enabled_api_key}
    end
  end
end
