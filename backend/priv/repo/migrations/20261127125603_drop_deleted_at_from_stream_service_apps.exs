defmodule VideoConference.Repo.Migrations.DropDeletedAtFromStreamServiceApps do
  use Ecto.Migration

  # SQLite cannot drop a column referenced by an index, so both partial
  # unique indexes are dropped first and recreated without the
  # `deleted_at` predicate afterwards.
  def up do
    drop index(:stream_service_apps, [:name], name: :stream_service_apps_name_index)

    drop index(:stream_service_apps, [:self], name: :stream_service_apps_one_self_index)

    alter table(:stream_service_apps) do
      remove :deleted_at
    end

    create unique_index(:stream_service_apps, [:name], name: :stream_service_apps_name_index)

    create unique_index(:stream_service_apps, [:self],
             name: :stream_service_apps_one_self_index,
             where: "self"
           )
  end

  def down do
    drop index(:stream_service_apps, [:name], name: :stream_service_apps_name_index)

    drop index(:stream_service_apps, [:self], name: :stream_service_apps_one_self_index)

    alter table(:stream_service_apps) do
      add :deleted_at, :utc_datetime_usec
    end

    create unique_index(:stream_service_apps, [:name],
             name: :stream_service_apps_name_index,
             where: "deleted_at IS NULL"
           )

    create unique_index(:stream_service_apps, [:self],
             name: :stream_service_apps_one_self_index,
             where: "self AND deleted_at IS NULL"
           )
  end
end
