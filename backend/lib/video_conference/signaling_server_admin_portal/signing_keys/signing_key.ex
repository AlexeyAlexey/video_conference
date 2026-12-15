defmodule VideoConference.SignalingServerAdminPortal.SigningKeys.SigningKey do
  @moduledoc """
  A JWT signing key pair, global to the signaling server admin portal —
  owned by no signaling server or application. The record `id` doubles
  as the JWT `kid`.

  `private_key` persists AES-256-GCM ciphertext produced by
  `SignalingServerAdminPortal.KeyEncryption` — the changeset receives
  the plaintext (pasted or server-generated) and encrypts it before
  insert. `algorithm`, `public_key`, and `private_key` are immutable
  after creation: `name` and `enabled` are the only editable fields.

  A pasted pair is validated before insert: the private key must parse,
  its key type must fit the selected algorithm, and its derived public
  half must equal the submitted `public_key`.

  Deletes are soft: `deleted_at` is set and `private_key` is nulled in
  the same write so a deleted record carries no usable secret. Every
  write is guarded by `lock_version` optimistic locking.
  """
  use Ecto.Schema
  import Ecto.Changeset

  alias VideoConference.SignalingServerAdminPortal.KeyEncryption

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
  schema "signing_keys" do
    field :name, :string
    field :algorithm, :string, default: "RS256"
    field :public_key, :string
    field :private_key, :string, redact: true
    field :enabled, :boolean, default: true
    field :lock_version, :integer, default: 1
    field :deleted_at, :utc_datetime_usec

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
  A changeset for registering a signing key pair.

  Requires `name`, `algorithm`, `public_key`, and `private_key`
  (plaintext — encrypted before insert). The submitted pair is
  validated by `validate_key_pair/1`.
  """
  def changeset(%__MODULE__{} = key, attrs) do
    key
    |> cast(attrs, [:name, :algorithm, :public_key, :private_key, :enabled])
    |> validate_required([:name, :algorithm, :public_key, :private_key])
    |> validate_inclusion(:algorithm, supported_algorithms())
    |> validate_key_pair()
    |> put_encrypted_private_key()
  end

  @doc """
  Validates a submitted `private_key`/`public_key` pair on any changeset
  carrying those fields: the private key must parse, its key type must
  fit the selected `algorithm`, and its derived public half must equal
  the submitted `public_key`. Skipped when `private_key` is blank —
  `validate_required/3` reports that instead.
  """
  def validate_key_pair(changeset) do
    case fetch_change(changeset, :private_key) do
      {:ok, private_pem} when is_binary(private_pem) and private_pem != "" ->
        case parse_private_key(private_pem) do
          {:ok, jwk, key_map} ->
            changeset
            |> validate_key_type(key_map)
            |> validate_public_key_match(jwk)

          :error ->
            add_error(changeset, :private_key, "is not a valid private key")
        end

      _ ->
        changeset
    end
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
  A changeset for toggling a signing key's enabled flag.
  """
  def enabled_changeset(%__MODULE__{} = key, attrs) do
    key
    |> cast(attrs, [:enabled])
    |> validate_required([:enabled])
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

  # Parses a PEM private key via JOSE, requiring it to actually carry a
  # private half ("d") — a pasted public key parses but can never sign.
  defp parse_private_key(pem) do
    with %JOSE.JWK{} = jwk <- safe_from_pem(pem),
         {_modules, key_map} <- JOSE.JWK.to_map(jwk),
         true <- Map.has_key?(key_map, "d") do
      {:ok, jwk, key_map}
    else
      _ -> :error
    end
  end

  # `JOSE.JWK.from_pem/1` returns `%JOSE.JWK{}` on success and an
  # `{:error, _}` tuple (or `[]`) otherwise; malformed DER can also
  # raise — every non-JWK result is an unparseable key.
  defp safe_from_pem(pem) do
    JOSE.JWK.from_pem(pem)
  rescue
    _ -> :error
  catch
    _, _ -> :error
  end

  defp validate_key_type(changeset, key_map) do
    case Map.fetch(@algorithms, get_field(changeset, :algorithm)) do
      {:ok, params} ->
        if key_type_matches?(key_map, params) do
          changeset
        else
          add_error(
            changeset,
            :algorithm,
            "requires #{required_key_type(params)} private key"
          )
        end

      :error ->
        changeset
    end
  end

  defp key_type_matches?(%{"kty" => "RSA"}, {:rsa, _bits}), do: true
  defp key_type_matches?(%{"kty" => "EC", "crv" => crv}, {:ec, crv}), do: true

  defp key_type_matches?(%{"kty" => "OKP", "crv" => "Ed25519"}, {:okp, :Ed25519}),
    do: true

  defp key_type_matches?(_key_map, _params), do: false

  defp required_key_type({:rsa, _bits}), do: "an RSA"
  defp required_key_type({:ec, crv}), do: "an EC #{crv}"
  defp required_key_type({:okp, :Ed25519}), do: "an Ed25519"

  defp validate_public_key_match(changeset, jwk) do
    case get_field(changeset, :public_key) do
      submitted when is_binary(submitted) and submitted != "" ->
        case safe_from_pem(submitted) do
          %JOSE.JWK{} = submitted_jwk ->
            if public_jwk_equal?(submitted_jwk, JOSE.JWK.to_public(jwk)) do
              changeset
            else
              add_error(changeset, :public_key, "does not match the private key")
            end

          _ ->
            add_error(changeset, :public_key, "is not a valid public key")
        end

      _ ->
        changeset
    end
  end

  # Compares the JWK maps rather than PEM strings — the same RSA public
  # key pastes equally well as "BEGIN PUBLIC KEY" (SPKI) or "BEGIN RSA
  # PUBLIC KEY" (PKCS#1).
  defp public_jwk_equal?(jwk_a, jwk_b) do
    {_modules_a, map_a} = JOSE.JWK.to_map(jwk_a)
    {_modules_b, map_b} = JOSE.JWK.to_map(jwk_b)
    map_a == map_b
  end

  defp put_encrypted_private_key(changeset) do
    case fetch_change(changeset, :private_key) do
      {:ok, plaintext} when is_binary(plaintext) and plaintext != "" ->
        put_change(changeset, :private_key, KeyEncryption.encrypt(plaintext))

      _ ->
        changeset
    end
  end
end
