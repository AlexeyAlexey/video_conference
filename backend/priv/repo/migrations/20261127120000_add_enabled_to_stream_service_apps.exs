defmodule VideoConference.Repo.Migrations.AddEnabledToStreamServiceApps do
  use Ecto.Migration

  def change do
    alter table(:stream_service_apps) do
      add :enabled, :boolean, default: false, null: false
    end
  end
end
