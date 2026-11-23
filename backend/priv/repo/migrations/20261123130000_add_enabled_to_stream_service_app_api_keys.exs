defmodule VideoConference.Repo.Migrations.AddEnabledToStreamServiceAppApiKeys do
  use Ecto.Migration

  def change do
    alter table(:stream_service_app_api_keys) do
      add :enabled, :boolean, default: true, null: false
    end

    create unique_index(:stream_service_app_api_keys, [:stream_service_app_id],
             name: :stream_service_app_api_keys_one_enabled_index,
             where: "enabled AND deleted_at IS NULL"
           )
  end
end
