defmodule VideoConference.StreamServerAdminPortal.Repo.Migrations.DropStreamServerPublicKeys do
  use Ecto.Migration

  def up do
    drop table(:stream_server_public_keys)
  end

  def down do
    create table(:stream_server_public_keys, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :application_id,
          references(:applications, type: :binary_id, on_delete: :delete_all),
          null: false

      add :name, :string
      add :key, :text, null: false
      add :enabled, :boolean, default: true, null: false
      add :description, :text
      add :lock_version, :integer, default: 1, null: false
      add :algorithm, :string, default: "RS256", null: false
      add :external_id, :binary_id
      add :deleted_at, :utc_datetime_usec

      timestamps()
    end

    create unique_index(:stream_server_public_keys, [:application_id, :external_id],
             where: "external_id IS NOT NULL AND deleted_at IS NULL"
           )
  end
end
