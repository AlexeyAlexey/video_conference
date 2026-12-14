defmodule VideoConference.SignalingServerAdminPortal.Repo.Migrations.CreateSignalingServers do
  use Ecto.Migration

  def change do
    create table(:signaling_servers, primary_key: false) do
      add :id, :binary_id, primary_key: true
      add :name, :string, null: false
      add :description, :text
      add :host, :string, null: false
      add :country, :string
      add :settings, :map

      add :load, :integer,
        null: false,
        default: 0,
        check: %{
          name: :load_must_be_between_0_and_100,
          expr: "load >= 0 AND load <= 100"
        }

      add :lock_version, :integer, default: 1, null: false

      timestamps()
    end

    create unique_index(:signaling_servers, [:host])

    create table(:signaling_server_applications, primary_key: false) do
      add :signaling_server_id,
          references(:signaling_servers, type: :binary_id, on_delete: :delete_all),
          null: false

      add :application_id,
          references(:applications, type: :binary_id, on_delete: :delete_all),
          null: false
    end

    create unique_index(:signaling_server_applications, [
             :signaling_server_id,
             :application_id
           ])
  end
end
