defmodule VideoConference.AdminPortal.SignalingServices do
  @moduledoc """
  The AdminPortal SignalingServices context.

  Keeps the local registry of remote signaling service applications —
  their remote ids, base URLs, and channel bindings (`channel_name`,
  chosen at creation and immutable afterwards). `self` marks the app
  representing this deployment per channel — at most one per
  `channel_name`. Apps cannot be deleted — `enabled` activates or
  deactivates them — and every write is guarded by `lock_version`
  optimistic locking.
  """

  import Ecto.Query, warn: false
  alias VideoConference.Repo

  alias VideoConference.AdminPortal.SignalingServices.SignalingServiceApp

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
end
