defmodule VideoConference.Repo.Migrations.AddSelfToStreamServiceApps do
  use Ecto.Migration

  def change do
    alter table(:stream_service_apps) do
      add :self, :boolean, default: false, null: false
    end

    create unique_index(:stream_service_apps, [:self],
             name: :stream_service_apps_one_self_index,
             where: "self AND deleted_at IS NULL"
           )
  end
end
