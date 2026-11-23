defmodule VideoConference.Repo.Migrations.CreateStreamServiceApps do
  use Ecto.Migration

  def change do
    create table(:stream_service_apps, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :name, :string, null: false
      add :host, :string, null: false
      add :lock_version, :integer, default: 1, null: false
      add :deleted_at, :utc_datetime_usec

      timestamps()
    end

    create unique_index(:stream_service_apps, [:name],
             name: :stream_service_apps_name_index,
             where: "deleted_at IS NULL"
           )

    create table(:stream_service_app_api_keys, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :stream_service_app_id,
          references(:stream_service_apps, type: :binary_id, on_delete: :delete_all),
          null: false

      add :name, :string, null: false
      add :api_key, :text
      add :lock_version, :integer, default: 1, null: false
      add :deleted_at, :utc_datetime_usec

      timestamps()
    end

    create index(:stream_service_app_api_keys, [:stream_service_app_id])
  end
end
