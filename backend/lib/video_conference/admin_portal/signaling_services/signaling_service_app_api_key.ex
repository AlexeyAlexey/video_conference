defmodule VideoConference.AdminPortal.SignalingServices.SignalingServiceAppApiKey do
  @moduledoc """
  An `saak_` API key secret belonging to a signaling service app.

  `api_key` persists AES-256-GCM ciphertext produced by
  `AdminPortal.SignalingServices.KeyEncryption` — the changeset receives
  the pasted plaintext and encrypts it before insert. The secret is
  immutable after creation (only `name` is editable). Deletes are soft:
  `deleted_at` is set and `api_key` is nulled in the same write so a
  deleted record carries no usable secret. Every write is guarded by
  `lock_version` optimistic locking.
  """
  use Ecto.Schema
  import Ecto.Changeset

  alias VideoConference.AdminPortal.SignalingServices.KeyEncryption
  alias VideoConference.AdminPortal.SignalingServices.SignalingServiceApp

  @primary_key {:id, :binary_id, autogenerate: true}
  schema "signaling_service_app_api_keys" do
    field :name, :string
    field :api_key, :string, redact: true
    field :enabled, :boolean, default: true
    field :lock_version, :integer, default: 1
    field :deleted_at, :utc_datetime_usec

    belongs_to :signaling_service_app, SignalingServiceApp, type: :string

    timestamps()
  end

  @doc """
  A changeset for registering an API key secret.

  Requires `name`, `api_key` (the pasted plaintext secret), and
  `signaling_service_app_id`. `enabled` defaults to `true`; at most one
  enabled key per app is allowed. The plaintext is encrypted into
  `api_key` before insert.
  """
  def changeset(%__MODULE__{} = api_key, attrs) do
    api_key
    |> cast(attrs, [:name, :api_key, :signaling_service_app_id, :enabled])
    |> validate_required([:name, :api_key, :signaling_service_app_id])
    |> put_encrypted_api_key()
    |> enabled_uniqueness()
    |> assoc_constraint(:signaling_service_app)
  end

  @doc """
  A changeset for toggling an API key's enabled flag. Enabling fails
  when the app already has an enabled key.
  """
  def enabled_changeset(%__MODULE__{} = api_key, attrs) do
    api_key
    |> cast(attrs, [:enabled])
    |> validate_required([:enabled])
    |> enabled_uniqueness()
    |> optimistic_lock(:lock_version)
  end

  @doc """
  A changeset for renaming an API key. The stored secret cannot be
  changed through it.
  """
  def name_changeset(%__MODULE__{} = api_key, attrs) do
    api_key
    |> cast(attrs, [:name])
    |> validate_required([:name])
    |> optimistic_lock(:lock_version)
  end

  @doc """
  A changeset that soft-deletes the key: sets `deleted_at` and nulls
  `api_key` in the same write.
  """
  def delete_changeset(%__MODULE__{} = api_key, deleted_at) do
    api_key
    |> change(deleted_at: deleted_at, api_key: nil)
    |> optimistic_lock(:lock_version)
  end

  # SQLite reports the violating constraint by indexed columns
  # ("<table>_<column>_index"), not by the partial index's real name
  # (:signaling_service_app_api_keys_one_enabled_index).
  defp enabled_uniqueness(changeset) do
    unique_constraint(changeset, :enabled,
      name: :signaling_service_app_api_keys_signaling_service_app_id_index,
      message: "only one enabled API key per app is allowed"
    )
  end

  defp put_encrypted_api_key(changeset) do
    case fetch_change(changeset, :api_key) do
      {:ok, plaintext} when is_binary(plaintext) and plaintext != "" ->
        put_change(changeset, :api_key, KeyEncryption.encrypt(plaintext))

      _ ->
        changeset
    end
  end
end
