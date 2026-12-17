defmodule VideoConference.Repo.Migrations.CreateSignalingServiceApps do
  use Ecto.Migration

  def change do
    create table(:signaling_service_apps, primary_key: false) do
      add :id, :string, primary_key: true
      add :name, :string, null: false
      add :description, :string
      add :host, :string, null: false
      add :channel_name, :string, null: false
      add :self, :boolean, default: false, null: false
      add :enabled, :boolean, default: false, null: false
      add :lock_version, :integer, default: 1, null: false

      timestamps()
    end

    create unique_index(:signaling_service_apps, [:channel_name],
             name: :signaling_service_apps_self_channel_index,
             where: "self"
           )
  end
end
