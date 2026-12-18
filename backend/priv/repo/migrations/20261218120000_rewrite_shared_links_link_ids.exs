defmodule VideoConference.Repo.Migrations.RewriteSharedLinksLinkIds do
  use Ecto.Migration

  import Ecto.Query

  alias VideoConference.Repo

  def up do
    for %{id: id} <- Repo.all(from(s in "shared_links", select: [:id])) do
      Repo.update_all(
        from(s in "shared_links", where: s.id == ^id),
        set: [link_id: nanoid()]
      )
    end

    drop index(:shared_links, [:phone_id, :link_id])
    drop index(:shared_links, [:link_id])
    create unique_index(:shared_links, [:link_id])
  end

  def down do
    drop index(:shared_links, [:link_id])
    create unique_index(:shared_links, [:phone_id, :link_id])
    create index(:shared_links, [:link_id])
  end

  defp nanoid do
    Base.url_encode64(:crypto.strong_rand_bytes(16), padding: false)
  end
end
