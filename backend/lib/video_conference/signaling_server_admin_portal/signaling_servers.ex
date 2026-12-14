defmodule VideoConference.SignalingServerAdminPortal.SignalingServers do
  @moduledoc """
  The SignalingServerAdminPortal SignalingServers context.

  Manages the portal's registry of physical signaling servers — the
  servers available to carry signaling channels — and their
  many-to-many assignment to applications.
  """

  import Ecto.Query, warn: false
  alias Ecto.Multi
  alias VideoConference.SignalingServerAdminPortal.EventStore
  alias VideoConference.SignalingServerAdminPortal.Repo

  alias VideoConference.SignalingServerAdminPortal.Applications.Application

  alias VideoConference.SignalingServerAdminPortal.SignalingServers.{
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
end
