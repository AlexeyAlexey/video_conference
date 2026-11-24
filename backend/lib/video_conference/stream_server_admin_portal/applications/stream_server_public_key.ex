defmodule VideoConference.StreamServerAdminPortal.Applications.StreamServerPublicKey do
  @moduledoc """
  A stream server public key belonging to an application.

  The portal stores only public key material the admin pastes in — there is
  no private key and no `key_id` column: the record's own UUID
  primary key serves as the key id that a stream server later uses
  to pick the public key verifying the application's signed JWT.
  """
  use Ecto.Schema
  import Ecto.Changeset

  alias VideoConference.StreamServerAdminPortal.Applications.Application

  # Mirrors the set AdminPortal.StreamService.StreamServiceSigningKey
  # holds — the two portals do not import each other.
  @algorithms %{
    "RS256" => {:rsa, 2048},
    "RS384" => {:rsa, 3072},
    "RS512" => {:rsa, 4096},
    "ES256" => {:ec, "P-256"},
    "ES384" => {:ec, "P-384"},
    "ES512" => {:ec, "P-521"},
    "EdDSA" => {:okp, :Ed25519}
  }

  @primary_key {:id, :binary_id, autogenerate: true}
  @foreign_key_type :binary_id
  schema "stream_server_public_keys" do
    field :name, :string
    field :key, :string
    field :algorithm, :string
    field :external_id, :binary_id
    field :enabled, :boolean
    field :description, :string
    field :lock_version, :integer, default: 1
    field :deleted_at, :utc_datetime_usec

    belongs_to :application, Application

    timestamps()
  end

  @doc """
  Returns the supported JWT signing algorithms, ordered alphabetically.
  """
  def supported_algorithms, do: @algorithms |> Map.keys() |> Enum.sort()

  @doc """
  A stream server public key changeset.

  Requires `key` and `application_id`. `name` is optional and not
  unique — the record's UUID is the key id that identifies it.
  `algorithm` must be one of `supported_algorithms/0`; `external_id`
  is an optional idempotency handle unique per application among
  live keys.
  """
  def changeset(%__MODULE__{} = key, attrs) do
    key
    |> cast(attrs, [
      :name,
      :key,
      :algorithm,
      :external_id,
      :enabled,
      :description,
      :application_id
    ])
    |> validate_required([:key, :application_id, :algorithm, :enabled])
    |> validate_inclusion(:algorithm, supported_algorithms())
    |> unique_constraint(:external_id,
      name: :stream_server_public_keys_application_id_external_id_index
    )
    |> assoc_constraint(:application)
  end

  @doc """
  A changeset for creating a stream server public key through the
  application API.

  Like `changeset/2` but stricter: `external_id` is required too
  and must be UUID-shaped. Missing or blank values report
  `can't be blank`; malformed values report `is invalid`.
  """
  def api_changeset(%__MODULE__{} = key, attrs) do
    key
    |> changeset(attrs)
    |> validate_required([:external_id])
    |> validate_uuid(:external_id)
  end

  # `:binary_id` cast accepts any binary, so the UUID shape must be
  # validated explicitly.
  defp validate_uuid(changeset, field) do
    validate_change(changeset, field, fn ^field, value ->
      case Ecto.UUID.cast(value) do
        {:ok, _uuid} -> []
        :error -> [{field, "is invalid"}]
      end
    end)
  end

  @doc """
  A changeset for renaming a stream server public key.
  """
  def name_changeset(%__MODULE__{} = key, attrs) do
    key
    |> cast(attrs, [:name])
    |> optimistic_lock(:lock_version)
  end

  @doc """
  A changeset for editing a stream server public key's description.
  """
  def description_changeset(%__MODULE__{} = key, attrs) do
    key
    |> cast(attrs, [:description])
    |> optimistic_lock(:lock_version)
  end

  @doc """
  A changeset that soft-deletes the key: sets `deleted_at`.
  """
  def delete_changeset(%__MODULE__{} = key, deleted_at) do
    key
    |> change(deleted_at: deleted_at)
    |> optimistic_lock(:lock_version)
  end

  @doc """
  A changeset for toggling a stream server public key's enabled flag.
  """
  def enabled_changeset(%__MODULE__{} = key, attrs) do
    key
    |> cast(attrs, [:enabled])
    |> validate_required([:enabled])
    |> optimistic_lock(:lock_version)
  end
end
