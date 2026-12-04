defmodule VideoConference.Repo.Migrations.AddCountryToSharedLinks do
  use Ecto.Migration

  def change do
    alter table(:shared_links) do
      add :country, :string
    end
  end
end
