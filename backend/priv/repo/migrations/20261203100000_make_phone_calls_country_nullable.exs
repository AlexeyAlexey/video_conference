defmodule VideoConference.Repo.Migrations.MakePhoneCallsCountryNullable do
  use Ecto.Migration

  def up do
    create table(:phone_calls_new) do
      # utc datetime in milliseconds
      add :called_at, :integer, null: false
      add :country, :string
    end

    execute(
      "INSERT INTO phone_calls_new (id, called_at, country) SELECT id, called_at, country FROM phone_calls"
    )

    drop table(:phone_calls)
    rename table(:phone_calls_new), to: table(:phone_calls)

    create index(:phone_calls, [:called_at])
  end

  def down do
    create table(:phone_calls_new) do
      # utc datetime in milliseconds
      add :called_at, :integer, null: false
      add :country, :string, null: false
    end

    execute(
      "INSERT INTO phone_calls_new (id, called_at, country) SELECT id, called_at, COALESCE(country, 'us') FROM phone_calls"
    )

    drop table(:phone_calls)
    rename table(:phone_calls_new), to: table(:phone_calls)

    create index(:phone_calls, [:called_at])
  end
end
