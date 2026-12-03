defmodule VideoConference.Repo.Migrations.AddCountryToPhoneCalls do
  use Ecto.Migration

  def up do
    create table(:phone_calls_new) do
      # utc datetime in milliseconds
      add :called_at, :integer, null: false
      add :country, :string, null: false
    end

    execute(
      "INSERT INTO phone_calls_new (id, called_at, country) SELECT id, called_at, 'us' FROM phone_calls"
    )

    drop table(:phone_calls)
    rename table(:phone_calls_new), to: table(:phone_calls)

    create index(:phone_calls, [:called_at])
  end

  def down do
    create table(:phone_calls_new) do
      # utc datetime in milliseconds
      add :called_at, :integer, null: false
    end

    execute("INSERT INTO phone_calls_new (id, called_at) SELECT id, called_at FROM phone_calls")

    drop table(:phone_calls)
    rename table(:phone_calls_new), to: table(:phone_calls)

    create index(:phone_calls, [:called_at])
  end
end
