defmodule VideoConference.TelephoneSwitchboard.SharedLinks do
  import Ecto.Query, warn: false

  alias VideoConference.Nanoid
  alias VideoConference.Repo

  alias VideoConference.TelephoneSwitchboard.SharedLinks.SharedLink
  alias VideoConference.Accounts.Scope
  alias VideoConference.Accounts.Phone

  alias VideoConference.TelephoneSwitchboard.SharedLinks.ConnectionCredentials

  def connection_credentials(
        link_id: link_id,
        password: password,
        stream_types: stream_types
      )
      when is_binary(link_id) and is_binary(password) do
    ConnectionCredentials.execute(
      link_id: link_id,
      password: password,
      stream_types: stream_types
    )
  end

  def connection_credentials(link_id: link_id, stream_types: stream_types)
      when is_binary(link_id) do
    ConnectionCredentials.execute(link_id: link_id, stream_types: stream_types)
  end

  def one_by(link_id: link_id) do
    Repo.one(from s in SharedLink, where: s.link_id == ^link_id)
    |> case do
      nil -> {:error, :not_found}
      shared_link -> {:ok, shared_link}
    end
  end

  def one_by(%Scope{phone: %Phone{id: phone_id}}, link_id: link_id) do
    Repo.one(from s in SharedLink, where: s.phone_id == ^phone_id and s.link_id == ^link_id)
    |> case do
      nil -> {:error, :not_found}
      shared_link -> {:ok, shared_link}
    end
  end

  def list(%Scope{phone: %Phone{id: phone_id}}) do
    Repo.all(from s in SharedLink, where: s.phone_id == ^phone_id, order_by: s.name)
  end

  def generate(%Scope{phone: %Phone{id: phone_id}}, %{
        "name" => name,
        "password" => password
      }) do
    password_required = true

    insert_with_link_id_retry(fn ->
      %SharedLink{}
      |> SharedLink.generate_changeset(
        %{
          "phone_id" => phone_id,
          "name" => name,
          "link_id" => Nanoid.generate(),
          "password" => password,
          "password_required" => password_required
        },
        password_required: password_required
      )
    end)
  end

  def generate(%Scope{phone: %Phone{id: phone_id}}, %{"name" => name}) do
    password_required = false

    insert_with_link_id_retry(fn ->
      %SharedLink{}
      |> SharedLink.generate_changeset(
        %{
          "phone_id" => phone_id,
          "name" => name,
          "link_id" => Nanoid.generate(),
          "password_required" => password_required
        },
        password_required: password_required
      )
    end)
  end

  def rename(%Scope{phone: %Phone{}} = scope, %{
        "id" => id,
        "name" => name
      }) do
    with {:ok, shared_link} <- find_for(scope, id: id) do
      shared_link
      |> SharedLink.rename_changeset(%{
        "name" => name
      })
      |> Repo.update()
    else
      {:error, :not_found} ->
        {:error, :not_found}

      {:error, error} ->
        {:error, error}
    end
  end

  def enable_password(%Scope{phone: %Phone{}} = scope, %{
        "id" => id,
        "password" => password
      }) do
    with {:ok, shared_link} <- find_for(scope, id: id) do
      shared_link
      |> SharedLink.enable_password_changeset(%{
        "password_required" => true,
        "password" => password
      })
      |> Repo.update()
    else
      {:error, :not_found} ->
        {:error, :not_found}

      {:error, error} ->
        {:error, error}
    end
  end

  def disable_password(%Scope{phone: %Phone{}} = scope, %{"id" => id}) do
    with {:ok, shared_link} <- find_for(scope, id: id) do
      shared_link
      |> SharedLink.disable_password_changeset(%{
        "password_required" => false,
        "hashed_password" => nil
      })
      |> Repo.update()
    else
      {:error, :not_found} ->
        {:error, :not_found}

      {:error, error} ->
        {:error, error}
    end
  end

  def remove(%Scope{phone: %Phone{id: phone_id}}, id) do
    with {:ok, shared_link} <- find_for(%Scope{phone: %Phone{id: phone_id}}, id: id),
         {:ok, shared_link} <- Repo.delete(shared_link) do
      {:ok, shared_link}
    else
      {:error, :not_found} ->
        {:error, :not_found}

      {:error, error} ->
        {:error, error}
    end
  end

  def find_for(%Scope{phone: %Phone{id: phone_id}}, id: id) do
    from(s in SharedLink, where: s.id == ^id and s.phone_id == ^phone_id)
    |> Repo.one()
    |> case do
      nil ->
        {:error, :not_found}

      shared_link ->
        {:ok, shared_link}
    end
  end

  @doc false
  def insert_with_link_id_retry(changeset_fun, attempts_left \\ 3) do
    case Repo.insert(changeset_fun.()) do
      {:error, %Ecto.Changeset{} = changeset} = error ->
        if attempts_left > 1 and link_id_taken?(changeset) do
          insert_with_link_id_retry(changeset_fun, attempts_left - 1)
        else
          error
        end

      result ->
        result
    end
  end

  defp link_id_taken?(%Ecto.Changeset{errors: errors}) do
    Enum.any?(errors, fn
      {:link_id, {_message, opts}} -> Keyword.get(opts, :constraint) == :unique
      _ -> false
    end)
  end
end
