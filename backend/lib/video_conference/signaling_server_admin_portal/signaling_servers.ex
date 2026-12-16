defmodule VideoConference.SignalingServerAdminPortal.SignalingServers do
  @moduledoc """
  The SignalingServerAdminPortal SignalingServers context.

  Manages the portal's registry of physical signaling servers — the
  servers available to carry signaling channels — and their
  many-to-many assignment to applications.
  """

  import Ecto.Query, warn: false
  alias Ecto.Multi
  alias VideoConference.SignalingServerAdminPortal.ApiKeySecret
  alias VideoConference.SignalingServerAdminPortal.EventStore
  alias VideoConference.SignalingServerAdminPortal.Repo

  alias VideoConference.SignalingServerAdminPortal.Applications.Application

  alias VideoConference.SignalingServerAdminPortal.SignalingServers.{
    ApiKey,
    SignalingServerApplication,
    SignalingServer,
    SignalingServerAdded,
    SignalingServerAssignedToApplication,
    SignalingServerCountryUpdated,
    SignalingServerDescriptionUpdated,
    SignalingServerRenamed,
    SignalingServerUnassignedFromApplication
  }

  @doc """
  Returns all signaling servers ordered by name, each with its assigned
  applications preloaded (ordered by name).

  Options:

    * `:application_id` — limits the list to servers assigned to the
      given application id, or to servers with no assigned application
      when `"unassigned"` is passed. `nil` or `""` lists every server.

    * `:search` — limits the list to servers whose `name` or `host`
      contains the given text (case-insensitive substring match). `nil`
      or `""` lists every server.

    * `:page` — together with `:per_page`, returns only that page of
      results. Both must be positive integers; otherwise the full
      filtered list is returned.
  """
  def list_signaling_servers(opts \\ []) do
    applications = from a in Application, order_by: [asc: a.name]

    SignalingServer
    |> filter_by_application(Keyword.get(opts, :application_id))
    |> filter_by_search(Keyword.get(opts, :search))
    |> order_by([s], asc: s.name)
    |> paginate(Keyword.get(opts, :page), Keyword.get(opts, :per_page))
    |> preload(applications: ^applications)
    |> Repo.all()
  end

  @doc """
  Returns the number of signaling servers matching the
  `:application_id` and `:search` filters accepted by
  `list_signaling_servers/1`.
  """
  def count_signaling_servers(opts \\ []) do
    SignalingServer
    |> filter_by_application(Keyword.get(opts, :application_id))
    |> filter_by_search(Keyword.get(opts, :search))
    |> Repo.aggregate(:count)
  end

  defp paginate(query, page, per_page)
       when is_integer(page) and is_integer(per_page) and page > 0 and per_page > 0 do
    query
    |> offset(^((page - 1) * per_page))
    |> limit(^per_page)
  end

  defp paginate(query, _page, _per_page), do: query

  defp filter_by_search(query, search) when search in [nil, ""], do: query

  defp filter_by_search(query, search) do
    pattern = "%#{search}%"

    from s in query,
      where: like(s.name, ^pattern) or like(s.host, ^pattern)
  end

  defp filter_by_application(query, application_id) when application_id in [nil, ""],
    do: query

  defp filter_by_application(query, "unassigned") do
    from s in query,
      left_join: j in SignalingServerApplication,
      on: j.signaling_server_id == s.id,
      where: is_nil(j.signaling_server_id)
  end

  defp filter_by_application(query, application_id) do
    from s in query,
      join: j in SignalingServerApplication,
      on: j.signaling_server_id == s.id,
      where: j.application_id == ^application_id
  end

  @doc """
  Gets a single signaling server with its assigned applications
  preloaded.

  Raises `Ecto.NoResultsError` if the signaling server does not exist.
  """
  def get_signaling_server!(id) do
    SignalingServer
    |> Repo.get!(id)
    |> Repo.preload(:applications)
  end

  @doc """
  Creates a signaling server.

  Commits the record and a `SignalingServerAdded` event on the
  server's stream in the same transaction.
  """
  def create_signaling_server(attrs \\ %{}) do
    Multi.new()
    |> Multi.insert(:signaling_server, SignalingServer.changeset(%SignalingServer{}, attrs))
    |> Multi.merge(fn %{signaling_server: signaling_server} ->
      EventStore.append([SignalingServerAdded.new(signaling_server)])
    end)
    |> Repo.transaction()
    |> transaction_result()
  end

  @doc """
  Renames a signaling server. `host` is immutable and cannot be changed
  through this function.

  Commits the update and a `SignalingServerRenamed` event on the
  server's stream in the same transaction.
  """
  def rename_signaling_server(id, name) do
    signaling_server = get_signaling_server!(id)

    Multi.new()
    |> Multi.update(
      :signaling_server,
      SignalingServer.name_changeset(signaling_server, %{"name" => name}),
      stale_error_field: :lock_version
    )
    |> Multi.merge(fn %{signaling_server: signaling_server} ->
      EventStore.append([SignalingServerRenamed.new(signaling_server)])
    end)
    |> Repo.transaction()
    |> transaction_result()
  end

  @doc """
  Updates a signaling server's description. `host` is immutable and
  cannot be changed through this function.

  Commits the update and a `SignalingServerDescriptionUpdated` event
  on the server's stream in the same transaction.
  """
  def edit_signaling_server_description(id, description) do
    signaling_server = get_signaling_server!(id)

    Multi.new()
    |> Multi.update(
      :signaling_server,
      SignalingServer.description_changeset(signaling_server, %{
        "description" => description
      }),
      stale_error_field: :lock_version
    )
    |> Multi.merge(fn %{signaling_server: signaling_server} ->
      EventStore.append([SignalingServerDescriptionUpdated.new(signaling_server)])
    end)
    |> Repo.transaction()
    |> transaction_result()
  end

  @doc """
  Updates a signaling server's country. `host` is immutable and cannot
  be changed through this function.

  Commits the update and a `SignalingServerCountryUpdated` event on
  the server's stream in the same transaction.
  """
  def edit_signaling_server_country(id, country) do
    signaling_server = get_signaling_server!(id)

    Multi.new()
    |> Multi.update(
      :signaling_server,
      SignalingServer.country_changeset(signaling_server, %{"country" => country}),
      stale_error_field: :lock_version
    )
    |> Multi.merge(fn %{signaling_server: signaling_server} ->
      EventStore.append([SignalingServerCountryUpdated.new(signaling_server)])
    end)
    |> Repo.transaction()
    |> transaction_result()
  end

  @doc """
  Sets a signaling server's current `load` (0–100).

  Accepts a signaling server id or a loaded `%SignalingServer{}`.
  Passing a stale copy still succeeds: load is volatile telemetry, not
  domain state, so the write is not guarded by `lock_version` (last
  writer wins) and appends no event.
  """
  def update_signaling_server_load(server_or_id, load) do
    server_or_id
    |> fetch_signaling_server()
    |> SignalingServer.load_changeset(%{"load" => load})
    |> Repo.update()
  end

  defp fetch_signaling_server(%SignalingServer{} = signaling_server), do: signaling_server
  defp fetch_signaling_server(id), do: get_signaling_server!(id)

  @doc """
  Returns an `%Ecto.Changeset{}` for tracking signaling server changes.
  """
  def change_signaling_server(%SignalingServer{} = signaling_server, attrs \\ %{}) do
    SignalingServer.changeset(signaling_server, attrs)
  end

  @doc """
  Assigns one application to a signaling server, returning the server
  reloaded with its applications preloaded. Assigning an already
  assigned application is a no-op.

  Commits the join row, a `lock_version` bump on the server, and a
  `SignalingServerAssignedToApplication` event on the server's stream
  in the same transaction.
  """
  def assign_application(signaling_server_id, application_id) do
    signaling_server = get_signaling_server!(signaling_server_id)

    {:ok, _changes} =
      Multi.new()
      |> Multi.insert(
        :assignment,
        %SignalingServerApplication{
          signaling_server_id: signaling_server_id,
          application_id: application_id
        },
        on_conflict: :nothing
      )
      |> Multi.update(
        :signaling_server,
        lock_bump_changeset(signaling_server),
        stale_error_field: :lock_version,
        force: true
      )
      |> Multi.merge(fn %{signaling_server: signaling_server} ->
        EventStore.append([
          SignalingServerAssignedToApplication.new(signaling_server, application_id)
        ])
      end)
      |> Repo.transaction()

    {:ok, get_signaling_server!(signaling_server_id)}
  end

  @doc """
  Removes one application's assignment from a signaling server,
  returning the server reloaded with its applications preloaded.
  Unassigning an application that is not assigned is a no-op.

  Commits the join row removal, a `lock_version` bump on the server,
  and a `SignalingServerUnassignedFromApplication` event on the
  server's stream in the same transaction.
  """
  def unassign_application(signaling_server_id, application_id) do
    signaling_server = get_signaling_server!(signaling_server_id)

    {:ok, _changes} =
      Multi.new()
      |> Multi.delete_all(
        :assignment,
        from(j in SignalingServerApplication,
          where:
            j.signaling_server_id == ^signaling_server_id and
              j.application_id == ^application_id
        )
      )
      |> Multi.update(
        :signaling_server,
        lock_bump_changeset(signaling_server),
        stale_error_field: :lock_version,
        force: true
      )
      |> Multi.merge(fn %{signaling_server: signaling_server} ->
        EventStore.append([
          SignalingServerUnassignedFromApplication.new(signaling_server, application_id)
        ])
      end)
      |> Repo.transaction()

    {:ok, get_signaling_server!(signaling_server_id)}
  end

  @doc """
  Returns whether the signaling server is assigned to the application
  via `signaling_server_applications`.
  """
  def assigned_to_application?(signaling_server_id, application_id) do
    Repo.exists?(
      from j in SignalingServerApplication,
        where:
          j.signaling_server_id == ^signaling_server_id and
            j.application_id == ^application_id
    )
  end

  defp lock_bump_changeset(%SignalingServer{} = signaling_server) do
    signaling_server
    |> Ecto.Changeset.change()
    |> Ecto.Changeset.optimistic_lock(:lock_version)
  end

  defp transaction_result({:ok, %{signaling_server: signaling_server}}),
    do: {:ok, signaling_server}

  defp transaction_result({:error, _operation, %Ecto.Changeset{} = changeset, _changes}),
    do: {:error, changeset}

  defp transaction_result({:error, _operation, error, _changes}), do: {:error, error}

  ## Signaling server API keys

  @doc """
  Returns the API keys of the given signaling server, ordered by name.
  """
  def list_signaling_server_api_keys(signaling_server_id) do
    Repo.all(
      from k in ApiKey,
        where: k.signaling_server_id == ^signaling_server_id,
        order_by: [asc: k.name]
    )
  end

  @doc """
  Gets a single signaling server API key.

  Raises `Ecto.NoResultsError` if the key does not exist.
  """
  def get_signaling_server_api_key!(id), do: Repo.get!(ApiKey, id)

  @doc """
  Gets a single enabled signaling server API key by its stored `prefix`
  (`"sigak_" <> prefix_id`), returning `{:error, :not_found}` when no
  enabled key carries the prefix — a disabled key is indistinguishable
  from an unknown prefix.
  """
  def get_signaling_server_api_key_by_prefix(prefix) when is_binary(prefix) do
    case Repo.get_by(ApiKey, prefix: prefix, enabled: true) do
      nil -> {:error, :not_found}
      api_key -> {:ok, api_key}
    end
  end

  @doc """
  Creates a signaling server API key with a freshly generated secret.

  Returns `{:ok, api_key}` where `api_key.plaintext_key` holds the
  generated secret — the only time it is available. Only the bcrypt hash
  is persisted.
  """
  def create_signaling_server_api_key(attrs \\ %{}) do
    prefix_id = Ecto.UUID.generate()
    secret = ApiKeySecret.generate("sigak", prefix_id)

    %ApiKey{}
    |> ApiKey.changeset(attrs)
    |> Ecto.Changeset.put_change(:prefix, ApiKeySecret.prefix("sigak", prefix_id))
    |> Ecto.Changeset.put_change(:hashed_api_key, ApiKeySecret.hash(secret))
    |> Repo.insert()
    |> case do
      {:ok, api_key} -> {:ok, %{api_key | plaintext_key: secret}}
      {:error, changeset} -> {:error, changeset}
    end
  end

  @doc """
  Renames a signaling server API key.

  Accepts a key id or a loaded `%ApiKey{}`. Passing a loaded record
  writes against its `lock_version`, so a write attempted with a stale
  copy fails on the `lock_version` field.
  """
  def rename_signaling_server_api_key(key_or_id, name) do
    key_or_id
    |> fetch_signaling_server_api_key()
    |> ApiKey.name_changeset(%{"name" => name})
    |> Repo.update(stale_error_field: :lock_version)
  end

  @doc """
  Updates a signaling server API key's description.

  Accepts a key id or a loaded `%ApiKey{}` — see
  `rename_signaling_server_api_key/2`.
  """
  def edit_signaling_server_api_key_description(key_or_id, description) do
    key_or_id
    |> fetch_signaling_server_api_key()
    |> ApiKey.description_changeset(%{"description" => description})
    |> Repo.update(stale_error_field: :lock_version)
  end

  @doc """
  Enables a signaling server API key.

  Accepts a key id or a loaded `%ApiKey{}` — see
  `rename_signaling_server_api_key/2`.
  """
  def enable_signaling_server_api_key(key_or_id) do
    key_or_id
    |> fetch_signaling_server_api_key()
    |> ApiKey.enabled_changeset(%{"enabled" => true})
    |> Repo.update(stale_error_field: :lock_version)
  end

  @doc """
  Disables a signaling server API key.

  Accepts a key id or a loaded `%ApiKey{}` — see
  `rename_signaling_server_api_key/2`.
  """
  def disable_signaling_server_api_key(key_or_id) do
    key_or_id
    |> fetch_signaling_server_api_key()
    |> ApiKey.enabled_changeset(%{"enabled" => false})
    |> Repo.update(stale_error_field: :lock_version)
  end

  defp fetch_signaling_server_api_key(%ApiKey{} = api_key), do: api_key
  defp fetch_signaling_server_api_key(id), do: get_signaling_server_api_key!(id)

  @doc """
  Returns an `%Ecto.Changeset{}` for tracking signaling server API key
  changes.
  """
  def change_signaling_server_api_key(%ApiKey{} = api_key, attrs \\ %{}) do
    ApiKey.changeset(api_key, attrs)
  end
end
