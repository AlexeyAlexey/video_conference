defmodule VideoConference.SignalingServerAdminPortal.Repo.Migrations.CreateEventStore do
  use Ecto.Migration

  defdelegate up, to: VideoConference.EventStore.Migration
  defdelegate down, to: VideoConference.EventStore.Migration
end
