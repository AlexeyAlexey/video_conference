defmodule VideoConference.StreamServerAdminPortal.Repo.Migrations.AddAlgorithmExternalIdAndDeletedAtToStreamServerPublicKeys do
  use Ecto.Migration

  def change do
    alter table(:stream_server_public_keys) do
      add :algorithm, :string, default: "RS256", null: false
      add :external_id, :binary_id
      add :deleted_at, :utc_datetime_usec
    end

    create unique_index(:stream_server_public_keys, [:application_id, :external_id],
             where: "external_id IS NOT NULL AND deleted_at IS NULL"
           )
  end
end
