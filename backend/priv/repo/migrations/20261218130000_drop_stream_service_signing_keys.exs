defmodule VideoConference.Repo.Migrations.DropStreamServiceSigningKeys do
  use Ecto.Migration

  def up do
    drop table(:stream_service_signing_keys)
  end

  def down do
    create table(:stream_service_signing_keys, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :stream_service_app_id,
          references(:stream_service_apps, type: :binary_id, on_delete: :delete_all),
          null: false

      add :name, :string, null: false
      add :key_id, :string
      add :algorithm, :string, null: false, default: "RS256"
      add :public_key, :text, null: false
      add :private_key, :text
      add :enabled, :boolean, null: false, default: true
      add :lock_version, :integer, default: 1, null: false
      add :deleted_at, :utc_datetime_usec

      timestamps()
    end

    create index(:stream_service_signing_keys, [:stream_service_app_id])

    create unique_index(:stream_service_signing_keys, [:stream_service_app_id, :key_id],
             where: "deleted_at IS NULL AND key_id IS NOT NULL"
           )
  end
end
