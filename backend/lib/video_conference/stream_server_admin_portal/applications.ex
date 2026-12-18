defmodule VideoConference.StreamServerAdminPortal.Applications do
  @moduledoc """
  The StreamServerAdminPortal Applications context.

  Manages third-party applications that integrate with the stream server,
  the API keys that authenticate them, and the stream server public keys
  that verify their signed JWTs. API key secrets are generated at
  creation, returned once as `plaintext_key`, and persisted only as a
  bcrypt hash.
  """

  import Ecto.Query, warn: false
  alias Ecto.Multi
  alias VideoConference.StreamServerAdminPortal.ApiKeySecret
  alias VideoConference.StreamServerAdminPortal.EventStore
  alias VideoConference.StreamServerAdminPortal.Repo

  alias VideoConference.StreamServerAdminPortal.StreamServers.{
    ApplicationStreamServer,
    StreamServer
  }

  alias VideoConference.StreamServerAdminPortal.Applications.{
    ApiKey,
    Application,
    ConnectionCredentials,
    ConnectionInfo,
    ApplicationDescriptionWasUpdated,
    ApplicationWasAdded,
    ApplicationWasDisabled,
    ApplicationWasEnabled,
    ApplicationWasRenamed,
    StreamServerPublicKey,
    StreamServerPublicKeyWasAdded,
    StreamServerPublicKeyWasDisabled,
    StreamServerPublicKeyWasEnabled,
    StreamServerPublicKeyWasRemoved
  }

  ## Applications

  @doc """
  Returns all applications, ordered by name.

  Options:

    * `:search` — limits the list to applications whose `name` contains
      the given text (case-insensitive substring match). `nil` or `""`
      lists every application.
  """
  def list_applications(opts \\ []) do
    Application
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
  Gets a single application.

  Raises `Ecto.NoResultsError` if the application does not exist.
  """
  def get_application!(id), do: Repo.get!(Application, id)

  @doc """
  Creates an application.

  Commits the record and an `ApplicationWasAdded` event on the
  application's stream in the same transaction.
  """
  def create_application(attrs \\ %{}) do
    Multi.new()
    |> Multi.insert(:application, Application.changeset(%Application{}, attrs))
    |> Multi.merge(fn %{application: application} ->
      EventStore.append([ApplicationWasAdded.new(application)])
    end)
    |> Repo.transaction()
    |> transaction_result()
  end

  @doc """
  Renames an application.
  """
  def rename_application(id, name) do
    application = get_application!(id)

    Multi.new()
    |> Multi.update(
      :application,
      Application.name_changeset(application, %{"name" => name}),
      stale_error_field: :lock_version
    )
    |> Multi.merge(fn %{application: application} ->
      EventStore.append([ApplicationWasRenamed.new(application)])
    end)
    |> Repo.transaction()
    |> transaction_result()
  end

  @doc """
  Updates an application's description.
  """
  def edit_application_description(id, description) do
    application = get_application!(id)

    Multi.new()
    |> Multi.update(
      :application,
      Application.description_changeset(application, %{"description" => description}),
      stale_error_field: :lock_version
    )
    |> Multi.merge(fn %{application: application} ->
      EventStore.append([ApplicationDescriptionWasUpdated.new(application)])
    end)
    |> Repo.transaction()
    |> transaction_result()
  end

  @doc """
  Enables an application.
  """
  def enable_application(id) do
    application = get_application!(id)

    Multi.new()
    |> Multi.update(
      :application,
      Application.enabled_changeset(application, %{"enabled" => true}),
      stale_error_field: :lock_version
    )
    |> Multi.merge(fn %{application: application} ->
      EventStore.append([ApplicationWasEnabled.new(application)])
    end)
    |> Repo.transaction()
    |> transaction_result()
  end

  @doc """
  Disables an application.
  """
  def disable_application(id) do
    application = get_application!(id)

    Multi.new()
    |> Multi.update(
      :application,
      Application.enabled_changeset(application, %{"enabled" => false}),
      stale_error_field: :lock_version
    )
    |> Multi.merge(fn %{application: application} ->
      EventStore.append([ApplicationWasDisabled.new(application)])
    end)
    |> Repo.transaction()
    |> transaction_result()
  end

  @doc """
  Returns an `%Ecto.Changeset{}` for tracking application changes.
  """
  def change_application(%Application{} = application, attrs \\ %{}) do
    Application.changeset(application, attrs)
  end

  defp transaction_result({:ok, %{application: application}}), do: {:ok, application}

  defp transaction_result({:ok, %{stream_server_public_key: key}}), do: {:ok, key}

  defp transaction_result({:error, _operation, %Ecto.Changeset{} = changeset, _changes}),
    do: {:error, changeset}

  defp transaction_result({:error, _operation, error, _changes}), do: {:error, error}

  ## API keys

  @doc """
  Returns the API keys of the given application, ordered by name.
  """
  def list_api_keys(application_id) do
    Repo.all(
      from k in ApiKey,
        where: k.application_id == ^application_id,
        order_by: [asc: k.name]
    )
  end

  @doc """
  Gets a single API key.

  Raises `Ecto.NoResultsError` if the key does not exist.
  """
  def get_api_key!(id), do: Repo.get!(ApiKey, id)

  @doc """
  Gets a single API key by its stored `prefix` (`"aak_" <> prefix_id`),
  returning `{:error, :not_found}` when no key carries the prefix.
  Disabled keys are returned — rejecting them is the caller's job.

  The `:application_enabled` filter additionally requires the key's
  owning application to be enabled: a key on a disabled application
  returns `{:error, :not_found}`, indistinguishable from an unknown
  prefix.
  """
  def get_api_key_by_prefix(prefix) when is_binary(prefix) do
    case Repo.get_by(ApiKey, prefix: prefix) do
      nil -> {:error, :not_found}
      api_key -> {:ok, api_key}
    end
  end

  def get_api_key_by_prefix(prefix, :application_enabled) when is_binary(prefix) do
    from(k in ApiKey,
      join: a in assoc(k, :application),
      where:
        k.prefix == ^prefix and
          a.enabled
    )
    |> Repo.one()
    |> case do
      nil -> {:error, :not_found}
      api_key -> {:ok, api_key}
    end
  end

  @doc """
  Creates an API key with a freshly generated secret.

  Returns `{:ok, api_key}` where `api_key.plaintext_key` holds the
  generated secret — the only time it is available. Only the bcrypt hash
  is persisted.
  """
  def create_api_key(attrs \\ %{}) do
    prefix_id = Ecto.UUID.generate()
    secret = generate_api_key_secret(prefix_id)

    %ApiKey{}
    |> ApiKey.changeset(attrs)
    |> Ecto.Changeset.put_change(:prefix, ApiKeySecret.prefix("aak", prefix_id))
    |> Ecto.Changeset.put_change(:hashed_api_key, ApiKeySecret.hash(secret))
    |> Repo.insert()
    |> case do
      {:ok, api_key} -> {:ok, %{api_key | plaintext_key: secret}}
      {:error, changeset} -> {:error, changeset}
    end
  end

  @doc """
  Renames an API key.

  Accepts a key id or a loaded `%ApiKey{}`. Passing a loaded record
  writes against its `lock_version`, so a write attempted with a stale
  copy fails on the `lock_version` field.
  """
  def rename_api_key(key_or_id, name) do
    key_or_id
    |> fetch_api_key()
    |> ApiKey.name_changeset(%{"name" => name})
    |> Repo.update(stale_error_field: :lock_version)
  end

  @doc """
  Updates an API key's description.

  Accepts a key id or a loaded `%ApiKey{}` — see `rename_api_key/2`.
  """
  def edit_api_key_description(key_or_id, description) do
    key_or_id
    |> fetch_api_key()
    |> ApiKey.description_changeset(%{"description" => description})
    |> Repo.update(stale_error_field: :lock_version)
  end

  @doc """
  Enables an API key.

  Accepts a key id or a loaded `%ApiKey{}` — see `rename_api_key/2`.
  """
  def enable_api_key(key_or_id) do
    key_or_id
    |> fetch_api_key()
    |> ApiKey.enabled_changeset(%{"enabled" => true})
    |> Repo.update(stale_error_field: :lock_version)
  end

  @doc """
  Disables an API key.

  Accepts a key id or a loaded `%ApiKey{}` — see `rename_api_key/2`.
  """
  def disable_api_key(key_or_id) do
    key_or_id
    |> fetch_api_key()
    |> ApiKey.enabled_changeset(%{"enabled" => false})
    |> Repo.update(stale_error_field: :lock_version)
  end

  defp fetch_api_key(%ApiKey{} = api_key), do: api_key
  defp fetch_api_key(id), do: get_api_key!(id)

  @doc """
  Returns an `%Ecto.Changeset{}` for tracking API key changes.
  """
  def change_api_key(%ApiKey{} = api_key, attrs \\ %{}) do
    ApiKey.changeset(api_key, attrs)
  end

  @doc """
  Generates a random API key secret in the form `aak_<prefix_id>_<random>`
  where `aak` ("application api key") marks the scope and `prefix_id`
  is an independently generated id, so leaked keys are recognizable in
  logs and config scans.

  Delegates to `ApiKeySecret.generate/2`, the shared implementation both
  API key scopes use.
  """
  def generate_api_key_secret(prefix_id) do
    ApiKeySecret.generate("aak", prefix_id)
  end

  ## Stream server public keys

  @doc """
  Returns the stream server public keys of the given application,
  ordered by name. Soft-deleted keys are excluded.
  """
  def list_stream_server_public_keys(application_id) do
    Repo.all(
      from k in StreamServerPublicKey,
        where: k.application_id == ^application_id and is_nil(k.deleted_at),
        order_by: [asc: k.name]
    )
  end

  @doc """
  Gets a single stream server public key.

  Raises `Ecto.NoResultsError` if the key does not exist or is
  soft-deleted.
  """
  def get_stream_server_public_key!(id),
    do: Repo.one!(from k in StreamServerPublicKey, where: k.id == ^id and is_nil(k.deleted_at))

  @doc """
  Returns whether an enabled application with the given id exists.
  """
  def enabled_application?(application_id) do
    Repo.exists?(from a in Application, where: a.id == ^application_id and a.enabled)
  end

  @doc """
  Resolves an authenticated `aak_` credential to its application.

  The credential is the `{:application, %ApiKey{}}` tuple `ApiKeyAuth`
  assigns to `conn.assigns.api_credential`. Returns
  `{:ok, %Application{}}` when the application is enabled;
  `{:error, :unauthorized}` for any other credential and
  `{:error, :not_found}` when the application is disabled or missing —
  the caller cannot distinguish the two.
  """
  def authenticated_application({:application, %ApiKey{} = api_key}) do
    case Repo.get_by(Application, id: api_key.application_id, enabled: true) do
      nil -> {:error, :not_found}
      %Application{} = application -> {:ok, application}
    end
  end

  def authenticated_application(_credential), do: {:error, :unauthorized}

  @doc """
  Gets an enabled stream server public key by id belonging to the
  given application.

  Returns `{:error, :not_found}` when the key does not exist, is
  disabled, was removed, or belongs to a different application — the
  caller cannot distinguish these cases.
  """
  def get_enabled_stream_server_public_key(application_id, public_key_id) do
    case Repo.one(
           from k in StreamServerPublicKey,
             where:
               k.id == ^public_key_id and k.application_id == ^application_id and k.enabled and
                 is_nil(k.deleted_at)
         ) do
      nil -> {:error, :not_found}
      key -> {:ok, key}
    end
  end

  @doc """
  Gets a stream server public key by id belonging to the given
  application, regardless of its `enabled` flag.

  Returns `{:error, :not_found}` when the key does not exist, was
  removed, or belongs to a different application, and
  `{:error, :invalid_application_id}` / `{:error, :invalid_public_key_id}`
  for malformed ids.
  """
  def get_stream_server_public_key(application_id, public_key_id) do
    with {:ok, application_id} <- validate_application_id(application_id),
         {:ok, public_key_id} <- validate_public_key_id(public_key_id),
         %StreamServerPublicKey{} = key <-
           Repo.one(
             from k in StreamServerPublicKey,
               where:
                 k.id == ^public_key_id and k.application_id == ^application_id and
                   is_nil(k.deleted_at)
           ) do
      {:ok, key}
    else
      {:error, _} = error -> error
      _ -> {:error, :not_found}
    end
  end

  defp validate_public_key_id(id) do
    case Ecto.UUID.cast(id) do
      {:ok, uuid} -> {:ok, uuid}
      :error -> {:error, :invalid_public_key_id}
    end
  end

  defp validate_application_id(id) do
    case Ecto.UUID.cast(id) do
      {:ok, uuid} -> {:ok, uuid}
      :error -> {:error, :invalid_application_id}
    end
  end

  @doc """
  Creates a stream server public key holding existing public key
  material. The record's generated UUID serves as its key id.

  Creation is idempotent on `external_id`: when the attrs carry an
  `external_id` already held by a live key of the same application,
  the existing key is returned — no duplicate is inserted and no
  `StreamServerPublicKeyWasAdded` event is appended. The partial
  unique index on `(application_id, external_id)` covers the race:
  an insert that loses it is resolved to the winner's record.
  """
  def create_stream_server_public_key(attrs \\ %{}) do
    application_id = Map.get(attrs, "application_id") || Map.get(attrs, :application_id)
    external_id = Map.get(attrs, "external_id") || Map.get(attrs, :external_id)

    case live_key_by_external_id(application_id: application_id, external_id: external_id) do
      %StreamServerPublicKey{} = existing ->
        {:ok, existing}

      nil ->
        %StreamServerPublicKey{}
        |> StreamServerPublicKey.changeset(attrs)
        |> insert_stream_server_public_key(application_id, external_id)
    end
  end

  @doc """
  Creates a stream server public key for the given application
  through the application API.

  Takes the API params shape: `application_id` is applied to the
  record and can never come from opts, `public_key` in opts maps to
  the `key` attribute, only `public_key`, `algorithm`, `enabled`,
  `external_id`, `name`, and `description` are read, and the strict
  `api_changeset` validates required fields and formats. Idempotent
  on `external_id` like `create_stream_server_public_key/1`.
  """
  def api_create_stream_server_public_key(application_id, opts) do
    changeset =
      StreamServerPublicKey.api_changeset(
        %StreamServerPublicKey{},
        api_key_attrs(application_id, opts)
      )

    if changeset.valid? do
      external_id = Ecto.Changeset.get_field(changeset, :external_id)

      case live_key_by_external_id(application_id: application_id, external_id: external_id) do
        %StreamServerPublicKey{} = existing ->
          {:ok, existing}

        nil ->
          insert_stream_server_public_key(changeset, application_id, external_id)
      end
    else
      {:error, changeset}
    end
  end

  @api_key_params ~w(public_key algorithm enabled external_id name description)

  defp api_key_attrs(application_id, opts) do
    opts
    |> Map.new(fn {key, value} -> {to_string(key), value} end)
    |> Map.take(@api_key_params)
    |> Map.new(fn
      {"public_key", value} -> {"key", value}
      {key, value} -> {key, value}
    end)
    |> Map.put("application_id", application_id)
  end

  defp insert_stream_server_public_key(changeset, application_id, external_id) do
    Multi.new()
    |> Multi.insert(:stream_server_public_key, changeset)
    |> Multi.merge(fn %{stream_server_public_key: key} ->
      EventStore.append([StreamServerPublicKeyWasAdded.new(key)])
    end)
    |> Repo.transaction()
    |> case do
      {:error, :stream_server_public_key, %Ecto.Changeset{} = error_changeset, _changes} ->
        with true <- external_id_taken?(error_changeset),
             %StreamServerPublicKey{} = existing <-
               live_key_by_external_id(
                 application_id: application_id,
                 external_id: external_id
               ) do
          {:ok, existing}
        else
          _ -> {:error, error_changeset}
        end

      result ->
        transaction_result(result)
    end
  end

  defp live_key_by_external_id(application_id: application_id, external_id: external_id)
       when is_binary(application_id) and is_binary(external_id) do
    Repo.one(
      from k in StreamServerPublicKey,
        where:
          k.application_id == ^application_id and k.external_id == ^external_id and
            is_nil(k.deleted_at)
    )
  end

  defp live_key_by_external_id(_opts), do: nil

  defp external_id_taken?(%Ecto.Changeset{errors: errors}) do
    Enum.any?(errors, fn
      {:external_id, {_message, opts}} -> opts[:constraint] == :unique
      _error -> false
    end)
  end

  @doc """
  Renames a stream server public key. The public key material is
  immutable and cannot be changed through this function.
  """
  def rename_stream_server_public_key(id, name) do
    id
    |> get_stream_server_public_key!()
    |> rename_stream_server_public_key_record(name)
  end

  @doc """
  Renames a stream server public key belonging to the given
  application.

  Like `rename_stream_server_public_key/2`, but resolves the key
  among the application's live keys only — a missing, removed, or
  foreign key returns `{:error, :not_found}`, malformed ids return
  `{:error, :invalid_application_id}` / `{:error, :invalid_public_key_id}`.
  """
  def rename_stream_server_public_key(application_id: application_id, id: id, name: name) do
    case get_stream_server_public_key(application_id, id) do
      {:ok, key} -> rename_stream_server_public_key_record(key, name)
      {:error, error} -> {:error, error}
    end
  end

  defp rename_stream_server_public_key_record(key, name) do
    key
    |> StreamServerPublicKey.name_changeset(%{"name" => name})
    |> Repo.update(stale_error_field: :lock_version)
  end

  @doc """
  Updates a stream server public key's description. The public key
  material is immutable and cannot be changed through this function.
  """
  def edit_stream_server_public_key_description(id, description) do
    id
    |> get_stream_server_public_key!()
    |> edit_stream_server_public_key_description_record(description)
  end

  @doc """
  Updates the description of a stream server public key belonging to
  the given application.

  Like `edit_stream_server_public_key_description/2`, but resolves
  the key among the application's live keys only — a missing,
  removed, or foreign key returns `{:error, :not_found}`, malformed ids
  return `{:error, :invalid_application_id}` / `{:error, :invalid_public_key_id}`.
  """
  def edit_stream_server_public_key_description(
        application_id: application_id,
        id: id,
        description: description
      ) do
    case get_stream_server_public_key(application_id, id) do
      {:ok, key} -> edit_stream_server_public_key_description_record(key, description)
      {:error, error} -> {:error, error}
    end
  end

  defp edit_stream_server_public_key_description_record(key, description) do
    key
    |> StreamServerPublicKey.description_changeset(%{"description" => description})
    |> Repo.update(stale_error_field: :lock_version)
  end

  @doc """
  Enables a stream server public key.

  Commits the update and a `StreamServerPublicKeyWasEnabled` event on
  the key's stream in the same transaction.

  Called with `application_id:` and `id:` keywords, resolves the key
  among the application's live keys only — a missing, removed, or
  foreign key returns `{:error, :not_found}`, malformed ids return
  `{:error, :invalid_application_id}` / `{:error, :invalid_public_key_id}` — and no
  event is appended.
  """
  def enable_stream_server_public_key(id) when is_binary(id) do
    id
    |> get_stream_server_public_key!()
    |> enable_stream_server_public_key_event()
  end

  def enable_stream_server_public_key(application_id: application_id, id: id) do
    case get_stream_server_public_key(application_id, id) do
      {:ok, key} -> enable_stream_server_public_key_event(key)
      {:error, error} -> {:error, error}
    end
  end

  defp enable_stream_server_public_key_event(key) do
    Multi.new()
    |> Multi.update(
      :stream_server_public_key,
      StreamServerPublicKey.enabled_changeset(key, %{"enabled" => true}),
      stale_error_field: :lock_version
    )
    |> Multi.merge(fn %{stream_server_public_key: key} ->
      EventStore.append([StreamServerPublicKeyWasEnabled.new(key)])
    end)
    |> Repo.transaction()
    |> transaction_result()
  end

  @doc """
  Disables a stream server public key.

  Commits the update and a `StreamServerPublicKeyWasDisabled` event on
  the key's stream in the same transaction.

  Called with `application_id:` and `id:` keywords, resolves the key
  among the application's live keys only — a missing, removed, or
  foreign key returns `{:error, :not_found}`, malformed ids return
  `{:error, :invalid_application_id}` / `{:error, :invalid_public_key_id}` — and no
  event is appended.
  """
  def disable_stream_server_public_key(id) when is_binary(id) do
    id
    |> get_stream_server_public_key!()
    |> disable_stream_server_public_key_event()
  end

  def disable_stream_server_public_key(application_id: application_id, id: id) do
    case get_stream_server_public_key(application_id, id) do
      {:ok, key} -> disable_stream_server_public_key_event(key)
      {:error, error} -> {:error, error}
    end
  end

  defp disable_stream_server_public_key_event(key) do
    Multi.new()
    |> Multi.update(
      :stream_server_public_key,
      StreamServerPublicKey.enabled_changeset(key, %{"enabled" => false}),
      stale_error_field: :lock_version
    )
    |> Multi.merge(fn %{stream_server_public_key: key} ->
      EventStore.append([StreamServerPublicKeyWasDisabled.new(key)])
    end)
    |> Repo.transaction()
    |> transaction_result()
  end

  @doc """
  Removes a stream server public key.

  Soft-deletes the record — sets `deleted_at` — and commits a
  `StreamServerPublicKeyWasRemoved` event on the key's stream in the
  same transaction. The event carries the incremented `lock_version`
  of the soft-delete write.

  Passing an already soft-deleted key raises `Ecto.NoResultsError` —
  a removed key is reported as missing, and no second tombstone event
  is appended.

  Called with `application_id:` and `id:` keywords, resolves the key
  among the application's live keys only — a missing, removed, or
  foreign key returns `{:error, :not_found}`, malformed ids return
  `{:error, :invalid_application_id}` / `{:error, :invalid_public_key_id}` — and no
  event is appended.
  """
  def remove_stream_server_public_key(%StreamServerPublicKey{deleted_at: deleted_at} = key) do
    if deleted_at, do: raise(Ecto.NoResultsError, queryable: StreamServerPublicKey)
    remove_stream_server_public_key_record(key)
  end

  def remove_stream_server_public_key(application_id: application_id, id: id) do
    case get_stream_server_public_key(application_id, id) do
      {:ok, key} -> remove_stream_server_public_key_record(key)
      {:error, error} -> {:error, error}
    end
  end

  defp remove_stream_server_public_key_record(key) do
    Multi.new()
    |> Multi.update(
      :stream_server_public_key,
      StreamServerPublicKey.delete_changeset(key, DateTime.utc_now()),
      stale_error_field: :lock_version
    )
    |> Multi.merge(fn %{stream_server_public_key: removed} ->
      EventStore.append([StreamServerPublicKeyWasRemoved.new(removed)])
    end)
    |> Repo.transaction()
    |> transaction_result()
  end

  @doc """
  Returns an `%Ecto.Changeset{}` for tracking stream server public key
  changes.
  """
  def change_stream_server_public_key(%StreamServerPublicKey{} = key, attrs \\ %{}) do
    StreamServerPublicKey.changeset(key, attrs)
  end

  ## Assigned stream servers

  @doc """
  Returns the stream servers assigned to the application grouped by
  `country`, as a `%{country => [%StreamServer{}]}` map of pools.

  `country_codes` limits the result to those countries; `[]` groups
  servers of every country, including servers without a `country`.
  Server `load` does not participate — selection within a pool is the
  caller's job (`ConnectionInfo` rendezvous-selects per key).
  """
  def stream_servers(
        application_id: application_id,
        country_codes: country_codes
      ) do
    StreamServer
    |> join(:inner, [s], j in ApplicationStreamServer, on: j.stream_server_id == s.id)
    |> where([_s, j], j.application_id == ^application_id)
    |> filter_stream_server_country(country_codes)
    |> Repo.all()
    |> Enum.group_by(& &1.country)
  end

  defp filter_stream_server_country(query, codes) when codes in [nil, []], do: query

  defp filter_stream_server_country(query, codes) do
    from [s, _j] in query, where: s.country in ^codes
  end

  @doc """
  Returns the unique `country` codes of the stream servers assigned
  to the application, sorted alphabetically. Servers without a
  `country` contribute nothing; server `load` does not affect
  membership.
  """
  def available_countries(application_id: application_id) do
    Repo.all(
      from s in StreamServer,
        join: j in ApplicationStreamServer,
        on: j.stream_server_id == s.id,
        where: j.application_id == ^application_id and not is_nil(s.country),
        distinct: true,
        order_by: [asc: s.country],
        select: s.country
    )
  end

  @doc """
  Resolves `keys` — a list of `%{key, country_code}` entries — to a
  list of connection info entries (`%{key:, country_code:, url:,
  cert_hash?:}`), one per requested entry in request order. Each
  entry's `country_code` is an ISO alpha-2 code or the `"any"`
  wildcard; the server is rendezvous-selected over the application's
  assigned pool in that entry's country — or over every assigned
  server for `"any"`. Delegates to `ConnectionInfo.execute/1`.
  """
  def connection_info(application_id: application_id, keys: keys) do
    ConnectionInfo.execute(application_id: application_id, keys: keys)
  end

  @doc """
  Resolves `keys` — a list of `%{key, country_code, stream_type}`
  entries — to a list of connection credential entries (`%{key:,
  country_code:, stream_type:, uri:, cert_hash?:, token:}`), one per
  requested entry in request order. Each entry's `country_code` is an
  ISO alpha-2 code or the `"any"` wildcard; the server is
  rendezvous-selected over the application's assigned pool in that
  entry's country — or over every assigned server for `"any"` — and
  `token` is a join JWT signed by the portal's first enabled,
  non-deleted signing key. Delegates to
  `ConnectionCredentials.execute/1`.
  """
  def connection_credentials(
        application_id: application_id,
        keys: keys,
        participant_id: participant_id,
        exp: exp
      ) do
    ConnectionCredentials.execute(
      application_id: application_id,
      keys: keys,
      participant_id: participant_id,
      exp: exp
    )
  end
end
