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
    RestAPI,
    StreamServiceApp,
    StreamServiceAppApiKey,
    StreamServiceSigningKey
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
  Returns whether the app has a live enabled API key — the credential
  used for remote stream service calls on the app's behalf. A disabled
  app reports false even when it holds an enabled key.
  """
  def has_enabled_api_key?(stream_service_app_id) do
    Repo.exists?(
      from k in StreamServiceAppApiKey,
        join: a in assoc(k, :stream_service_app),
        where:
          k.stream_service_app_id == ^stream_service_app_id and is_nil(k.deleted_at) and
            k.enabled == true and a.enabled == true
    )
  end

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

  # Resolves the app's remote credential — the enabled app's remote
  # `host` plus the decrypted secret of its enabled API key (at most
  # one exists per the enabled uniqueness constraint). Returns
  # `{:error, :no_enabled_api_key}` when the app is disabled, has no
  # enabled key, or its stored ciphertext fails to decrypt.
  defp enabled_api_key_secret(app_id) do
    credential =
      Repo.one(
        from k in StreamServiceAppApiKey,
          join: a in assoc(k, :stream_service_app),
          where:
            k.stream_service_app_id == ^app_id and is_nil(k.deleted_at) and
              a.enabled == true and k.enabled == true,
          select: {a.host, k}
      )

    case credential do
      {host, api_key} -> decrypt_credential(host, api_key)
      nil -> {:error, :no_enabled_api_key}
    end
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

  When `key_id` is present the remote service is checked first — as in
  `set_signing_key_id/2`: the remote record's `key`, `enabled` flag, and
  `algorithm` must match the submitted values; a mismatch or remote
  failure aborts the insert.
  """
  def create_signing_key(attrs \\ %{}) do
    changeset = StreamServiceSigningKey.changeset(%StreamServiceSigningKey{}, attrs)

    with :ok <- check_remote_key_id(changeset) do
      Repo.insert(changeset)
    end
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

        error ->
          error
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

  A published key — one with `key_id` already set — cannot be edited
  and returns `{:error, :already_published}`; use
  `set_signing_key_id/2` for the remote-checked edit path.

  Accepts a key id or a loaded `%StreamServiceSigningKey{}` — see
  `rename_app/2`.
  """
  def edit_signing_key_id(key_or_id, key_id) do
    key = fetch_signing_key(key_or_id)

    if StreamServiceSigningKey.published?(key) do
      {:error, :already_published}
    else
      key
      |> StreamServiceSigningKey.key_id_changeset(%{"key_id" => key_id})
      |> Repo.update(stale_error_field: :lock_version)
    end
  end

  @doc """
  Sets a signing key's `key_id` — pointing at a remote id — keeping
  the remote service in sync.

  Setting `key_id` from blank to a value fetches the new id's
  remote public key — which also validates the id exists remotely —
  and requires its public key, `enabled` flag, and `algorithm` to
  match the local record; a mismatch aborts with `{:error,
  {:remote_mismatch, field, local, remote}}` so the admin can fix
  the remote record first.

  A published key — one with `key_id` set — cannot be changed: any
  different submitted value, repoint or clear, returns `{:error,
  :already_published}`. Deleting the key unpublishes it — see
  `delete_signing_key/1`. Submitting the current value returns the
  key unchanged. A submitted value that is not a UUID returns
  `{:error, :invalid_key_id}` before any remote call.
  """
  def set_signing_key_id(key_or_id, new_key_id) do
    key = fetch_signing_key(key_or_id)
    submitted = normalize_submitted_key_id(new_key_id)

    cond do
      submitted == key.key_id ->
        {:ok, key}

      StreamServiceSigningKey.published?(key) ->
        {:error, :already_published}

      not StreamServiceSigningKey.valid_key_id?(submitted) ->
        {:error, :invalid_key_id}

      true ->
        with :ok <- check_remote_key(key.stream_service_app_id, key, submitted) do
          store_key_id(key, submitted)
        end
    end
  end

  @doc """
  Enables a signing key. Fails on the `key_id` field when the key has no
  `key_id` set. For a published key the remote public key is enabled
  first — the local flag is written only on remote success.

  Accepts a key id or a loaded `%StreamServiceSigningKey{}` — see
  `rename_app/2`.
  """
  def enable_signing_key(key_or_id), do: set_signing_key_enabled(key_or_id, true)

  @doc """
  Disables a signing key. Always allowed; for a published key the
  remote public key is disabled first — the local flag is written only
  on remote success.

  Accepts a key id or a loaded `%StreamServiceSigningKey{}` — see
  `rename_app/2`.
  """
  def disable_signing_key(key_or_id), do: set_signing_key_enabled(key_or_id, false)

  defp set_signing_key_enabled(key_or_id, enabled) do
    key = fetch_signing_key(key_or_id)

    with :ok <- sync_remote_enabled(key, enabled) do
      key
      |> StreamServiceSigningKey.enabled_changeset(%{"enabled" => enabled})
      |> Repo.update(stale_error_field: :lock_version)
    end
  end

  @doc """
  Publishes an unpublished signing key's public half to the app's
  remote stream service and stores the returned `key_id` on the key.

  Sends the key's `public_key`, `algorithm`, `enabled` (false —
  unpublished keys are always disabled), `name`, and `external_id`
  (the signing key's own id, so a retried call returns the same remote
  record instead of creating a duplicate). The remote add runs before
  the local `key_id` write; a remote failure or a missing enabled API
  key returns an error and leaves the key untouched. The private key
  is never decrypted for or included in the request.
  """
  def publish_signing_key(%StreamServiceApp{} = app, key_or_id) do
    key = fetch_signing_key(key_or_id)

    if StreamServiceSigningKey.published?(key) do
      {:error, :already_published}
    else
      with {:ok, host, secret} <- enabled_api_key_secret(app.id),
           {:ok, body} <-
             RestAPI.add_public_key(host, secret, %{
               public_key: key.public_key,
               algorithm: key.algorithm,
               enabled: key.enabled,
               name: key.name,
               external_id: key.id
             }),
           {:ok, key_id} <- remote_key_id(body) do
        edit_signing_key_id(key, key_id)
      end
    end
  end

  defp remote_key_id(%{"key_id" => key_id}) when is_binary(key_id), do: {:ok, key_id}
  defp remote_key_id(_body), do: {:error, :unexpected_response}

  defp normalize_submitted_key_id(key_id) when is_binary(key_id) do
    case String.trim(key_id) do
      "" -> nil
      trimmed -> trimmed
    end
  end

  defp normalize_submitted_key_id(_key_id), do: nil

  # Unpublished keys have no remote record; the mutation stays local.
  defp sync_remote_enabled(%StreamServiceSigningKey{key_id: nil}, _enabled), do: :ok

  defp sync_remote_enabled(%StreamServiceSigningKey{} = key, enabled) do
    remote_set_enabled(key.stream_service_app_id, key.key_id, enabled)
  end

  # A `key_id` on a new key binds it to an existing remote record — the
  # same check `set_signing_key_id/2` runs for persisted keys: fetch the
  # remote record and require its `key`, `enabled` flag, and `algorithm`
  # to match the submitted values. Invalid changesets skip the remote
  # round-trip — validation errors take precedence.
  defp check_remote_key_id(%Ecto.Changeset{valid?: true} = changeset) do
    case Ecto.Changeset.get_field(changeset, :key_id) do
      key_id when is_binary(key_id) ->
        check_remote_key(
          Ecto.Changeset.get_field(changeset, :stream_service_app_id),
          Ecto.Changeset.apply_changes(changeset),
          key_id
        )

      _ ->
        :ok
    end
  end

  defp check_remote_key_id(%Ecto.Changeset{}), do: :ok

  # Setting a `key_id` fetches the new remote record — which also
  # validates the id exists remotely — and requires its public key,
  # `enabled` flag, and `algorithm` to match the local record. A
  # failure leaves the key untouched.
  defp check_remote_key(app_id, key, key_id) do
    with {:ok, host, secret} <- enabled_api_key_secret(app_id) do
      remote_key_matches?(host, secret, key, key_id)
    end
  end

  defp remote_key_matches?(host, secret, key, key_id) do
    case RestAPI.get_public_key(host, secret, key_id) do
      {:ok, %{"key" => public_key, "enabled" => enabled, "algorithm" => algorithm}}
      when is_binary(public_key) and is_boolean(enabled) and is_binary(algorithm) ->
        cond do
          String.replace(public_key, "\n", "") != String.replace(key.public_key, "\n", "") ->
            {:error, {:remote_mismatch, :public_key}}

          algorithm != key.algorithm ->
            {:error, {:remote_mismatch, :algorithm, key.algorithm, algorithm}}

          enabled != key.enabled ->
            {:error, {:remote_mismatch, :enabled, key.enabled, enabled}}

          true ->
            :ok
        end

      {:ok, _body} ->
        {:error, :unexpected_response}

      error ->
        error
    end
  end

  defp store_key_id(key, submitted) do
    key
    |> StreamServiceSigningKey.key_id_changeset(%{"key_id" => submitted})
    |> Repo.update(stale_error_field: :lock_version)
  end

  defp remote_set_enabled(app_id, key_id, enabled) do
    with {:ok, host, secret} <- enabled_api_key_secret(app_id) do
      set_remote_enabled(host, secret, key_id, enabled)
    end
  end

  defp set_remote_enabled(host, secret, key_id, enabled) do
    if enabled do
      RestAPI.enable_public_key(host, secret, key_id)
    else
      RestAPI.disable_public_key(host, secret, key_id)
    end
    |> case do
      {:ok, _body} -> :ok
      error -> error
    end
  end

  defp remote_remove_key_id(_app_id, nil), do: :ok

  defp remote_remove_key_id(app_id, key_id) do
    with {:ok, host, secret} <- enabled_api_key_secret(app_id) do
      # A remote 404 means the record is already gone — the desired end
      # state, so the local mutation proceeds.
      case RestAPI.remove_public_key(host, secret, key_id) do
        {:ok, _body} -> :ok
        {:error, 404, _body} -> :ok
        error -> error
      end
    end
  end

  @doc """
  Returns an `%Ecto.Changeset{}` for tracking signing key changes.
  """
  def change_signing_key(%StreamServiceSigningKey{} = key, attrs \\ %{}) do
    StreamServiceSigningKey.changeset(key, attrs)
  end

  @doc """
  Soft-deletes a signing key: sets `deleted_at` and nulls `private_key`
  in the same write, so the deleted row carries no usable secret. For a
  published key the remote public key is removed first — a remote 404
  counts as already removed, any other remote failure aborts the
  delete and keeps the record.
  """
  def delete_signing_key(%StreamServiceSigningKey{} = key) do
    with :ok <- remote_remove_key(key) do
      key
      |> StreamServiceSigningKey.delete_changeset(DateTime.utc_now())
      |> Repo.update(stale_error_field: :lock_version)
    end
  end

  defp remote_remove_key(%StreamServiceSigningKey{key_id: nil}), do: :ok

  defp remote_remove_key(%StreamServiceSigningKey{} = key) do
    remote_remove_key_id(key.stream_service_app_id, key.key_id)
  end

  defp fetch_signing_key(%StreamServiceSigningKey{} = key), do: key
  defp fetch_signing_key(id), do: get_signing_key!(id)

  @doc """
  Decrypts a stored signing key `private_key` ciphertext, returning
  `{:ok, plaintext}` or `:error`.
  """
  def decrypt_signing_key(%StreamServiceSigningKey{private_key: ciphertext})
      when is_binary(ciphertext) do
    KeyEncryption.decrypt(ciphertext)
  end

  def decrypt_signing_key(%StreamServiceSigningKey{}), do: :error

  @doc """
  Returns the `self` app's JWT signing parameters — `{:ok,
  %{application_id: id, key_id: kid, private_key: pem, algorithm:
  alg}}` of the app marked `self` and its first enabled published
  signing key (ordered by `inserted_at`), with the stored private key
  decrypted. Returns `{:error, :no_self_app}` when no enabled app is
  marked `self`, and `{:error, :no_enabled_signing_key}` when it has no
  enabled published key or its stored private key fails to decrypt.
  """
  def self_signing_parameters do
    Repo.one(
      from a in StreamServiceApp,
        left_join: k in assoc(a, :signing_keys),
        on: is_nil(k.deleted_at) and k.enabled == true and not is_nil(k.key_id),
        where: a.self == true and a.enabled == true,
        order_by: [asc: k.inserted_at],
        limit: 1,
        select: {a.id, k}
    )
    |> case do
      nil -> {:error, :no_self_app}
      {_app_id, nil} -> {:error, :no_enabled_signing_key}
      {app_id, key} -> signing_parameters(app_id, key)
    end
  end

  defp signing_parameters(application_id, %StreamServiceSigningKey{} = key) do
    with {:ok, private_key} <- decrypt_signing_key(key) do
      {:ok,
       %{
         application_id: application_id,
         key_id: key.key_id,
         private_key: private_key,
         algorithm: key.algorithm
       }}
    else
      _ -> {:error, :no_enabled_signing_key}
    end
  end
end
