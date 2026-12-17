defmodule VideoConference.Repo.Migrations.CreateSignalingServiceAppApiKeys do
  use Ecto.Migration

  def change do
    create table(:signaling_service_app_api_keys, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :signaling_service_app_id,
          references(:signaling_service_apps, type: :string, on_delete: :delete_all),
          null: false

      add :name, :string, null: false
      add :api_key, :text
      add :enabled, :boolean, default: true, null: false
      add :lock_version, :integer, default: 1, null: false
      add :deleted_at, :utc_datetime_usec

      timestamps()
    end

    create index(:signaling_service_app_api_keys, [:signaling_service_app_id])

    create unique_index(:signaling_service_app_api_keys, [:signaling_service_app_id],
             name: :signaling_service_app_api_keys_one_enabled_index,
             where: "enabled AND deleted_at IS NULL"
           )
  end
end
