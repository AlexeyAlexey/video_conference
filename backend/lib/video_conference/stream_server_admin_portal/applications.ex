defmodule VideoConference.StreamServerAdminPortal.Applications do
  @moduledoc """
  The StreamServerAdminPortal Applications context.

  Manages third-party applications that integrate with the stream server
  and the API keys that authenticate them. API key secrets are generated
  at creation, returned once as `plaintext_key`, and persisted only as a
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
    ApplicationDescriptionWasUpdated,
    ApplicationWasAdded,
    ApplicationWasDisabled,
    ApplicationWasEnabled,
    ApplicationWasRenamed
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

  ## Assigned stream servers

  @doc """
  Returns the stream servers assigned to the application grouped by
  `country`, as a `%{country => [%StreamServer{}]}` map of pools.

  `country_codes` limits the result to those countries; `[]` groups
  servers of every country, including servers without a `country`.
  Server `load` does not participate — selection within a pool is the
  caller's job (`ConnectionCredentials` rendezvous-selects per key).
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
