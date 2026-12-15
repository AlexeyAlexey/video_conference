defmodule VideoConference.SignalingServerAdminPortal.Applications do
  @moduledoc """
  The SignalingServerAdminPortal Applications context.

  Manages third-party applications that integrate with the signaling
  server and the API keys that authenticate them. Each application binds
  to a signaling channel through its `channel_name`, chosen at creation
  time and immutable afterwards. API key secrets are generated at
  creation, returned once as `plaintext_key`, and persisted only as a
  bcrypt hash.
  """

  import Ecto.Query, warn: false
  alias Ecto.Multi
  alias VideoConference.SignalingServerAdminPortal.ApiKeySecret
  alias VideoConference.SignalingServerAdminPortal.EventStore
  alias VideoConference.SignalingServerAdminPortal.Repo

  alias VideoConference.SignalingServerAdminPortal.Applications.{
    ApiKey,
    Application,
    ApplicationDescriptionUpdated,
    ApplicationAdded,
    ApplicationDisabled,
    ApplicationEnabled,
    ApplicationRenamed
  }

  @doc """
  Returns applications, ordered by name.

  Options:

    * `:page` — the 1-based page to return (requires `:per_page`).
      `nil` returns every application.
    * `:per_page` — the page size (requires `:page`). `nil` returns
      every application.
    * `:search` — limits the list to applications whose `name` contains
      the given text (case-insensitive substring match). `nil` or `""`
      lists every application.
  """
  def list_applications(opts \\ []) do
    Application
    |> filter_by_search(Keyword.get(opts, :search))
    |> order_by([a], asc: a.name)
    |> paginate(Keyword.get(opts, :page), Keyword.get(opts, :per_page))
    |> Repo.all()
  end

  defp filter_by_search(query, search) when search in [nil, ""], do: query

  defp filter_by_search(query, search) do
    pattern = "%#{search}%"
    from a in query, where: like(a.name, ^pattern)
  end

  @doc """
  Returns the number of applications.
  """
  def count_applications(_opts \\ []) do
    Repo.aggregate(Application, :count)
  end

  defp paginate(query, page, per_page)
       when is_integer(page) and is_integer(per_page) and page > 0 and per_page > 0 do
    query
    |> offset(^((page - 1) * per_page))
    |> limit(^per_page)
  end

  defp paginate(query, _page, _per_page), do: query

  @doc """
  Gets a single application.

  Raises `Ecto.NoResultsError` if the application does not exist.
  """
  def get_application!(id), do: Repo.get!(Application, id)

  @doc """
  Creates an application.

  Commits the record and an `ApplicationAdded` event on the
  application's stream in the same transaction.
  """
  def create_application(attrs \\ %{}) do
    Multi.new()
    |> Multi.insert(:application, Application.changeset(%Application{}, attrs))
    |> Multi.merge(fn %{application: application} ->
      EventStore.append([ApplicationAdded.new(application)])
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
      EventStore.append([ApplicationRenamed.new(application)])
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
      EventStore.append([ApplicationDescriptionUpdated.new(application)])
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
      EventStore.append([ApplicationEnabled.new(application)])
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
      EventStore.append([ApplicationDisabled.new(application)])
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

  ## Application API keys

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
  Gets a single application API key.

  Raises `Ecto.NoResultsError` if the key does not exist.
  """
  def get_api_key!(id), do: Repo.get!(ApiKey, id)

  @doc """
  Gets a single application API key by its stored `prefix`
  (`"saak_" <> prefix_id`), returning `{:error, :not_found}` when no
  key carries the prefix. Disabled keys are returned — rejecting them
  is the caller's job.
  """
  def get_api_key_by_prefix(prefix) when is_binary(prefix) do
    case Repo.get_by(ApiKey, prefix: prefix) do
      nil -> {:error, :not_found}
      api_key -> {:ok, api_key}
    end
  end

  @doc """
  Creates an application API key with a freshly generated secret.

  Returns `{:ok, api_key}` where `api_key.plaintext_key` holds the
  generated secret — the only time it is available. Only the bcrypt hash
  is persisted.
  """
  def create_api_key(attrs \\ %{}) do
    prefix_id = Ecto.UUID.generate()
    secret = ApiKeySecret.generate("saak", prefix_id)

    %ApiKey{}
    |> ApiKey.changeset(attrs)
    |> Ecto.Changeset.put_change(:prefix, ApiKeySecret.prefix("saak", prefix_id))
    |> Ecto.Changeset.put_change(:hashed_api_key, ApiKeySecret.hash(secret))
    |> Repo.insert()
    |> case do
      {:ok, api_key} -> {:ok, %{api_key | plaintext_key: secret}}
      {:error, changeset} -> {:error, changeset}
    end
  end

  @doc """
  Renames an application API key.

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
  Updates an application API key's description.

  Accepts a key id or a loaded `%ApiKey{}` — see `rename_api_key/2`.
  """
  def edit_api_key_description(key_or_id, description) do
    key_or_id
    |> fetch_api_key()
    |> ApiKey.description_changeset(%{"description" => description})
    |> Repo.update(stale_error_field: :lock_version)
  end

  @doc """
  Enables an application API key.

  Accepts a key id or a loaded `%ApiKey{}` — see `rename_api_key/2`.
  """
  def enable_api_key(key_or_id) do
    key_or_id
    |> fetch_api_key()
    |> ApiKey.enabled_changeset(%{"enabled" => true})
    |> Repo.update(stale_error_field: :lock_version)
  end

  @doc """
  Disables an application API key.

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
  Returns an `%Ecto.Changeset{}` for tracking application API key
  changes.
  """
  def change_api_key(%ApiKey{} = api_key, attrs \\ %{}) do
    ApiKey.changeset(api_key, attrs)
  end

  defp transaction_result({:ok, %{application: application}}), do: {:ok, application}

  defp transaction_result({:error, _operation, %Ecto.Changeset{} = changeset, _changes}),
    do: {:error, changeset}

  defp transaction_result({:error, _operation, error, _changes}), do: {:error, error}
end
