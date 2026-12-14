defmodule VideoConference.SignalingServerAdminPortal.SignalingServers.SignalingServer do
  @moduledoc """
  A physical signaling server registered in the signaling server admin
  portal.

  `settings` is a free-form map for future keys. Servers are assigned
  to applications through the `applications` many-to-many association.
  """
  use Ecto.Schema
  import Ecto.Changeset

  alias VideoConference.Countries
  alias VideoConference.SignalingServerAdminPortal.Applications.Application
  alias VideoConference.SignalingServerAdminPortal.Repo
  alias VideoConference.SignalingServerAdminPortal.SignalingServers.SignalingServerApplication

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  schema "signaling_servers" do
    field :name, :string
    field :description, :string
    field :host, :string
    field :country, :string
    field :settings, :map, default: %{}
    field :load, :integer, default: 0
    field :lock_version, :integer, default: 1

    many_to_many :applications, Application,
      join_through: SignalingServerApplication,
      join_keys: [signaling_server_id: :id, application_id: :id],
      on_replace: :delete

    timestamps()
  end

  @doc """
  A signaling server changeset.

  Requires a `name` and a unique `host`, and restricts `country` to the
  supported ISO alpha-2 codes in `Countries`. `description` and
  `settings` are optional.
  """
  def changeset(%__MODULE__{} = signaling_server, attrs) do
    signaling_server
    |> cast(attrs, [:name, :description, :host, :country, :settings])
    |> validate_required([:name, :host])
    |> validate_inclusion(:country, Countries.codes())
    |> unsafe_validate_unique(:host, Repo)
    |> unique_constraint(:host)
  end

  @doc """
  A changeset for renaming a signaling server. `host` is immutable and
  cannot be changed through this changeset.
  """
  def name_changeset(%__MODULE__{} = signaling_server, attrs) do
    signaling_server
    |> cast(attrs, [:name])
    |> validate_required([:name])
    |> optimistic_lock(:lock_version)
  end

  @doc """
  A changeset for editing a signaling server's description.
  """
  def description_changeset(%__MODULE__{} = signaling_server, attrs) do
    signaling_server
    |> cast(attrs, [:description])
    |> optimistic_lock(:lock_version)
  end

  @doc """
  A changeset for editing a signaling server's country, restricted to
  the supported ISO alpha-2 codes in `Countries`.
  """
  def country_changeset(%__MODULE__{} = signaling_server, attrs) do
    signaling_server
    |> cast(attrs, [:country])
    |> validate_inclusion(:country, Countries.codes())
    |> optimistic_lock(:lock_version)
  end

  @doc """
  A changeset for setting a signaling server's current load, an integer
  from 0 to 100. Load is volatile telemetry: the update is deliberately
  not guarded by `lock_version`, so last writer wins.
  """
  def load_changeset(%__MODULE__{} = signaling_server, attrs) do
    signaling_server
    |> cast(attrs, [:load])
    |> validate_number(:load, greater_than_or_equal_to: 0, less_than_or_equal_to: 100)
  end
end
