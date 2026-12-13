defmodule VideoConference.EventStore.Migration do
  @moduledoc """
  Shared `up`/`down` creating the event store tables in a portal
  database.

  Each portal's `CreateEventStore` migration is a thin delegating
  wrapper so every event store ships the identical schema — no copied
  table definitions:

      defmodule VideoConference.SomePortal.Repo.Migrations.CreateEventStore do
        use Ecto.Migration

        defdelegate up, to: VideoConference.EventStore.Migration
        defdelegate down, to: VideoConference.EventStore.Migration
      end

  Creates `events` (`seq` primary key giving a global insertion order,
  unique `[:stream_id, :version]`), `streams` (unique `stream_id`,
  seeded with the reserved `"$all"` global counter at `id: 0`,
  `version: 0`), and `event_listeners` (unique `name`, durable
  per-listener cursor and status).
  """

  use Ecto.Migration

  def up do
    create table(:events, primary_key: false) do
      add :seq, :integer, primary_key: true
      add :stream_id, :string, null: false
      add :version, :integer, null: false
      add :event_type, :string, null: false
      add :payload, :binary, null: false
      add :added_at, :utc_datetime_usec, null: false
    end

    create unique_index(:events, [:stream_id, :version])

    create table(:streams, primary_key: false) do
      add :id, :integer, primary_key: true
      add :stream_id, :string, null: false
      add :version, :bigint, default: 0, null: false
      add :created_at, :utc_datetime_usec, null: false
      add :deleted_at, :utc_datetime_usec
    end

    create unique_index(:streams, [:stream_id])

    create table(:event_listeners, primary_key: false) do
      add :id, :integer, primary_key: true
      add :name, :string, null: false
      add :description, :string, null: false, default: ""
      add :last_seen_seq, :bigint, null: false, default: 0
      add :status, :string, null: false, default: "ok"
      add :last_error, :string
    end

    create unique_index(:event_listeners, [:name])

    flush()

    repo().insert_all("streams", [
      [id: 0, stream_id: "$all", version: 0, created_at: DateTime.utc_now()]
    ])
  end

  def down do
    drop table(:event_listeners)
    drop table(:streams)
    drop table(:events)
  end
end
