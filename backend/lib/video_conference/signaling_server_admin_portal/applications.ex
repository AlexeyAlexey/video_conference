defmodule VideoConference.SignalingServerAdminPortal.Applications do
  @moduledoc """
  The SignalingServerAdminPortal Applications context.

  Manages third-party applications that integrate with the signaling
  server. Each application binds to a signaling channel through its
  `channel_name`, chosen at creation time and immutable afterwards.
  """

  import Ecto.Query, warn: false
  alias Ecto.Multi
  alias VideoConference.SignalingServerAdminPortal.EventStore
  alias VideoConference.SignalingServerAdminPortal.Repo

  alias VideoConference.SignalingServerAdminPortal.Applications.{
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
  """
  def list_applications(opts \\ []) do
    Application
    |> order_by([a], asc: a.name)
    |> paginate(Keyword.get(opts, :page), Keyword.get(opts, :per_page))
    |> Repo.all()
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

  defp transaction_result({:ok, %{application: application}}), do: {:ok, application}

  defp transaction_result({:error, _operation, %Ecto.Changeset{} = changeset, _changes}),
    do: {:error, changeset}

  defp transaction_result({:error, _operation, error, _changes}), do: {:error, error}
end
