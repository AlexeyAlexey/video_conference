defmodule VideoConference.SignalingServerAdminPortal.Applications.Application do
  @moduledoc """
  A third-party application that integrates with the signaling server.

  Each application binds to one signaling channel through its
  `channel_name`, chosen at creation time from `channel_names/0` and
  immutable afterwards.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @channel_names ~w(shared_link_conference phone_call)
  @shared_link_id_max_length 64

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  schema "applications" do
    field :name, :string
    field :description, :string
    field :enabled, :boolean, default: true
    field :channel_name, :string
    field :lock_version, :integer, default: 1

    timestamps()
  end

  @doc """
  Returns the channel names an application's `channel_name` may take.
  """
  def channel_names, do: @channel_names

  @doc """
  Returns the maximum allowed length of a `shared_link_id` in
  shared-link connection-credentials requests.
  """
  def shared_link_id_max_length, do: @shared_link_id_max_length

  @doc """
  An application changeset.

  Requires a `name` and a `channel_name` from `channel_names/0`.
  `description` and `enabled` are optional.
  """
  def changeset(%__MODULE__{} = application, attrs) do
    application
    |> cast(attrs, [:name, :description, :enabled, :channel_name])
    |> validate_required([:name, :channel_name])
    |> validate_inclusion(:channel_name, @channel_names)
  end

  @doc """
  A changeset for renaming an application. Keeps the required-name
  validation.
  """
  def name_changeset(%__MODULE__{} = application, attrs) do
    application
    |> cast(attrs, [:name])
    |> validate_required([:name])
    |> optimistic_lock(:lock_version)
  end

  @doc """
  A changeset for editing an application's description.
  """
  def description_changeset(%__MODULE__{} = application, attrs) do
    application
    |> cast(attrs, [:description])
    |> optimistic_lock(:lock_version)
  end

  @doc """
  A changeset for toggling an application's enabled flag.
  """
  def enabled_changeset(%__MODULE__{} = application, attrs) do
    application
    |> cast(attrs, [:enabled])
    |> validate_required([:enabled])
    |> optimistic_lock(:lock_version)
  end
end
