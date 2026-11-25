defmodule VideoConference.Repo.Migrations.AddSigningKeyAppKeyIdUniqueIndex do
  use Ecto.Migration

  def change do
    create unique_index(:stream_service_signing_keys, [:stream_service_app_id, :key_id],
             where: "deleted_at IS NULL AND key_id IS NOT NULL"
           )
  end
end
