defmodule VideoConference.SignalingServerAdminPortal.Repo.Migrations.CreateSigningKeys do
  use Ecto.Migration

  def change do
    create table(:signing_keys, primary_key: false) do
      add :id, :binary_id, primary_key: true

      add :name, :string, null: false
      add :algorithm, :string, null: false, default: "RS256"
      add :public_key, :text, null: false
      add :private_key, :text
      add :enabled, :boolean, null: false, default: true
      add :lock_version, :integer, default: 1, null: false
      add :deleted_at, :utc_datetime_usec

      timestamps()
    end
  end
end
