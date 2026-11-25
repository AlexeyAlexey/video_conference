defmodule VideoConference.AdminPortal.StreamService.StreamServiceSigningKey do
  @moduledoc """
  A JWT signing key pair owned by a stream service app.

  `private_key` persists AES-256-GCM ciphertext produced by
  `AdminPortal.StreamService.KeyEncryption` — the changeset receives the
  plaintext (pasted or server-generated) and encrypts it before insert.
  `public_key`, `private_key`, `algorithm`, and `stream_service_app_id`
  are immutable after creation: `name`, `key_id`, and `enabled` are the
  only editable fields.

  A key can be `enabled` only when `key_id` is present — a JWT without
  a `kid` is unverifiable. On insert, a missing `key_id` silently forces
  the record to be created disabled; the `enabled_changeset` (per-field
  toggle) instead rejects enabling without a `key_id`, and clearing
  `key_id` on an enabled key disables it.

  Deletes are soft: `deleted_at` is set and `private_key` is nulled in
  the same write so a deleted record carries no usable secret. Every
  write is guarded by `lock_version` optimistic locking.
  """
  use Ecto.Schema
  import Ecto.Changeset

  alias VideoConference.AdminPortal.StreamService.KeyEncryption
  alias VideoConference.AdminPortal.StreamService.StreamServiceApp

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
  schema "stream_service_signing_keys" do
    field :name, :string
    field :key_id, :string
    field :algorithm, :string, default: "RS256"
    field :public_key, :string
    field :private_key, :string, redact: true
    field :enabled, :boolean, default: true
    field :lock_version, :integer, default: 1
    field :deleted_at, :utc_datetime_usec

    belongs_to :stream_service_app, StreamServiceApp

    timestamps()
  end

  @doc """
  Returns the supported JWT signing algorithms, ordered alphabetically.
  """
  def supported_algorithms, do: @algorithms |> Map.keys() |> Enum.sort()

  @doc """
  Returns the `JOSE.JWK.generate_key/1` parameters for a supported
  algorithm. Raises `KeyError` for an unsupported one.
  """
  def jose_key_params(algorithm), do: Map.fetch!(@algorithms, algorithm)

  @doc """
  Returns whether the key is published — its `key_id` links to the
  matching public-key record on the remote stream service.
  """
  def published?(%__MODULE__{key_id: key_id}), do: not is_nil(key_id)

  @doc """
  Returns whether a `key_id` value is a well-formed UUID — the shape of
  the remote stream server public key ids it points at.
  """
  def valid_key_id?(value) when is_binary(value),
    do: match?({:ok, _}, Ecto.UUID.cast(value))

  def valid_key_id?(_value), do: false

  @doc """
  A changeset for registering a signing key pair.

  Requires `name`, `algorithm`, `public_key`, `private_key` (plaintext —
  encrypted before insert), and `stream_service_app_id`. `key_id` is
  optional; when it is blank the record is created with `enabled` forced
  to `false` since an enabled key needs a `kid` for JWT verification.
  """
  def changeset(%__MODULE__{} = key, attrs) do
    key
    |> cast(attrs, [
      :name,
      :key_id,
      :algorithm,
      :public_key,
      :private_key,
      :enabled,
      :stream_service_app_id
    ])
    |> validate_required([:name, :algorithm, :public_key, :private_key, :stream_service_app_id])
    |> validate_inclusion(:algorithm, supported_algorithms())
    |> normalize_key_id()
    |> validate_key_id_uuid()
    |> put_encrypted_private_key()
    |> disable_without_key_id()
    |> assoc_constraint(:stream_service_app)
    |> unique_constraint(:key_id,
      name: :stream_service_signing_keys_stream_service_app_id_key_id_index
    )
  end

  @doc """
  A changeset for renaming a signing key. The stored secrets cannot be
  changed through it.
  """
  def name_changeset(%__MODULE__{} = key, attrs) do
    key
    |> cast(attrs, [:name])
    |> validate_required([:name])
    |> optimistic_lock(:lock_version)
  end

  @doc """
  A changeset for editing a signing key's `key_id` (the id of the
  matching public-key record in the stream server admin portal). Clearing
  `key_id` on an enabled key forces `enabled` to `false`.
  """
  def key_id_changeset(%__MODULE__{} = key, attrs) do
    key
    |> cast(attrs, [:key_id])
    |> normalize_key_id()
    |> validate_key_id_uuid()
    |> disable_without_key_id()
    |> unique_constraint(:key_id,
      name: :stream_service_signing_keys_stream_service_app_id_key_id_index
    )
    |> optimistic_lock(:lock_version)
  end

  @doc """
  A changeset for toggling a signing key's enabled flag. Enabling fails
  on `key_id` when the key has none.
  """
  def enabled_changeset(%__MODULE__{} = key, attrs) do
    key
    |> cast(attrs, [:enabled])
    |> validate_required([:enabled])
    |> require_key_id_to_enable()
    |> optimistic_lock(:lock_version)
  end

  @doc """
  A changeset that soft-deletes the key: sets `deleted_at` and nulls
  `private_key` in the same write.
  """
  def delete_changeset(%__MODULE__{} = key, deleted_at) do
    key
    |> change(deleted_at: deleted_at, private_key: nil)
    |> optimistic_lock(:lock_version)
  end

  defp normalize_key_id(changeset) do
    case get_change(changeset, :key_id) do
      key_id when is_binary(key_id) ->
        case String.trim(key_id) do
          "" -> put_change(changeset, :key_id, nil)
          trimmed -> put_change(changeset, :key_id, trimmed)
        end

      _ ->
        changeset
    end
  end

  defp validate_key_id_uuid(changeset) do
    validate_change(changeset, :key_id, fn :key_id, key_id ->
      if valid_key_id?(key_id), do: [], else: [key_id: "must be a valid UUID"]
    end)
  end

  defp disable_without_key_id(changeset) do
    if get_field(changeset, :enabled) == true and
         blank?(get_field(changeset, :key_id)) do
      put_change(changeset, :enabled, false)
    else
      changeset
    end
  end

  defp require_key_id_to_enable(changeset) do
    if get_change(changeset, :enabled) == true and
         blank?(get_field(changeset, :key_id)) do
      add_error(changeset, :key_id, "must be set before the key can be enabled")
    else
      changeset
    end
  end

  defp blank?(value), do: is_nil(value) or String.trim(to_string(value)) == ""

  defp put_encrypted_private_key(changeset) do
    case fetch_change(changeset, :private_key) do
      {:ok, plaintext} when is_binary(plaintext) and plaintext != "" ->
        put_change(changeset, :private_key, KeyEncryption.encrypt(plaintext))

      _ ->
        changeset
    end
  end
end
