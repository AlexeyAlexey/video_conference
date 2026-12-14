defmodule VideoConference.SignalingServerAdminPortal.Repo.Migrations.CreateApplications do
  use Ecto.Migration

  def change do
    create table(:applications, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :name, :string, null: false
      add :description, :text
      add :enabled, :boolean, default: true, null: false
      add :channel_name, :string, null: false
      add :lock_version, :integer, default: 1, null: false

      timestamps()
    end
  end
end
