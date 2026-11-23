defmodule VideoConference.Repo.Migrations.DropStreamServersAndPublicStreamServerKeys do
  use Ecto.Migration

  def change do
    drop table(:public_stream_server_keys)
    drop table(:stream_servers)
  end
end
