defmodule VideoConference.SignalingServerAdminPortal.SigningKeys do
  @moduledoc """
  The SignalingServerAdminPortal SigningKeys context.

  Manages the portal-global registry of JWT signing key pairs — the
  private halves used to sign tokens that let an application connect to
  a signaling server. Keys belong to no signaling server or
  application; a key's record id doubles as the JWT `kid`.

  Keys are soft-deleted (`deleted_at`) and every update is guarded by
  `lock_version` optimistic locking; deleting a key also wipes its
  stored secret. Mutations emit no event-store events — the registry is
  plain record state, not aggregate state.
  """

  import Ecto.Query, warn: false
  alias VideoConference.SignalingServerAdminPortal.KeyEncryption
  alias VideoConference.SignalingServerAdminPortal.Repo
  alias VideoConference.SignalingServerAdminPortal.SigningKeys.SigningKey

  @doc """
  Returns all non-deleted signing keys, ordered by name.
  """
  def list_signing_keys do
    Repo.all(
      from k in SigningKey,
        where: is_nil(k.deleted_at),
        order_by: [asc: k.name]
    )
  end

  @doc """
  Gets a single non-deleted signing key.

  Raises `Ecto.NoResultsError` if the key does not exist or is deleted.
  """
  def get_signing_key!(id) do
    Repo.one!(from k in SigningKey, where: k.id == ^id and is_nil(k.deleted_at))
  end

  @doc """
  Gets an enabled, non-deleted signing key by id.

  Returns `{:error, :not_found}` when the key does not exist, is
  disabled, or is deleted — the caller cannot distinguish these cases.
  """
  def get_enabled_signing_key(id) do
    case Repo.one(
           from k in SigningKey,
             where: k.id == ^id and k.enabled and is_nil(k.deleted_at)
         ) do
      nil -> {:error, :not_found}
      key -> {:ok, key}
    end
  end

  @doc """
  Registers a pasted signing key pair. `attrs` carries `name`,
  `algorithm`, `public_key`, `private_key` (plaintext — encrypted
  before it is stored), and `enabled`. The pair is validated before
  insert — see `SigningKeys.SigningKey.changeset/2`.
  """
  def create_signing_key(attrs \\ %{}) do
    %SigningKey{}
    |> SigningKey.changeset(attrs)
    |> Repo.insert()
  end

  @doc """
  Generates a key pair for the given supported algorithm via JOSE and
  returns `{public_pem, private_pem}`.
  """
  def generate_key_pair(algorithm) do
    jwk = JOSE.JWK.generate_key(SigningKey.jose_key_params(algorithm))
    {_jwk, public_pem} = JOSE.JWK.to_public(jwk) |> JOSE.JWK.to_pem()
    {_jwk, private_pem} = JOSE.JWK.to_pem(jwk)
    {public_pem, private_pem}
  end

  @doc """
  Generates a signing key pair server-side for the algorithm in `attrs`
  (default `RS256`) and registers it. On success returns `{:ok, key,
  public_pem}` — the PEM is the same `public_key` stored on the record,
  returned separately so the caller can display it once. The plaintext
  private key only exists transiently inside this call.
  """
  def generate_signing_key(attrs \\ %{}) do
    attrs = Map.new(attrs, fn {k, v} -> {to_string(k), v} end)
    algorithm = Map.get(attrs, "algorithm") || "RS256"

    if algorithm in SigningKey.supported_algorithms() do
      {public_pem, private_pem} = generate_key_pair(algorithm)

      attrs
      |> Map.merge(%{"public_key" => public_pem, "private_key" => private_pem})
      |> create_signing_key()
      |> case do
        {:ok, key} ->
          {:ok, key, public_pem}

        {:error, %Ecto.Changeset{} = changeset} ->
          {:error, Ecto.Changeset.delete_change(changeset, :private_key)}

        error ->
          error
      end
    else
      {:error, SigningKey.changeset(%SigningKey{}, attrs)}
    end
  end

  @doc """
  Renames a signing key.

  Accepts a key id or a loaded `%SigningKey{}`. Passing a loaded record
  writes against its `lock_version`, so a write attempted with a stale
  copy fails on the `lock_version` field.
  """
  def rename_signing_key(key_or_id, name) do
    key_or_id
    |> fetch_signing_key()
    |> SigningKey.name_changeset(%{"name" => name})
    |> Repo.update(stale_error_field: :lock_version)
  end

  @doc """
  Enables a signing key.

  Accepts a key id or a loaded `%SigningKey{}` — see
  `rename_signing_key/2`.
  """
  def enable_signing_key(key_or_id), do: set_signing_key_enabled(key_or_id, true)

  @doc """
  Disables a signing key.

  Accepts a key id or a loaded `%SigningKey{}` — see
  `rename_signing_key/2`.
  """
  def disable_signing_key(key_or_id), do: set_signing_key_enabled(key_or_id, false)

  defp set_signing_key_enabled(key_or_id, enabled) do
    key_or_id
    |> fetch_signing_key()
    |> SigningKey.enabled_changeset(%{"enabled" => enabled})
    |> Repo.update(stale_error_field: :lock_version)
  end

  @doc """
  Returns an `%Ecto.Changeset{}` for tracking signing key changes.
  """
  def change_signing_key(%SigningKey{} = key, attrs \\ %{}) do
    SigningKey.changeset(key, attrs)
  end

  @doc """
  Soft-deletes a signing key: sets `deleted_at` and nulls `private_key`
  in the same write, so the deleted row carries no usable secret.
  """
  def delete_signing_key(%SigningKey{} = key) do
    key
    |> SigningKey.delete_changeset(DateTime.utc_now())
    |> Repo.update(stale_error_field: :lock_version)
  end

  @doc """
  Returns the first enabled, non-deleted signing key ordered by
  `inserted_at` — the key join JWTs are signed with — or `nil` when no
  usable key exists.
  """
  def first_enabled_signing_key do
    Repo.one(
      from k in SigningKey,
        where: is_nil(k.deleted_at) and k.enabled,
        order_by: [asc: k.inserted_at],
        limit: 1
    )
  end

  @doc """
  Decrypts a signing key's stored `private_key` ciphertext, returning
  `{:ok, pem}` or `:error` when the key carries no usable secret.
  """
  def decrypt_signing_key(%SigningKey{private_key: ciphertext})
      when is_binary(ciphertext),
      do: KeyEncryption.decrypt(ciphertext)

  def decrypt_signing_key(_key), do: :error

  defp fetch_signing_key(%SigningKey{} = key), do: key
  defp fetch_signing_key(id), do: get_signing_key!(id)
end
