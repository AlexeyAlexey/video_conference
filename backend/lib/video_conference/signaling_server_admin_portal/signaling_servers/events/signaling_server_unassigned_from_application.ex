defmodule VideoConference.SignalingServerAdminPortal.SignalingServers.SignalingServerUnassignedFromApplication do
  @moduledoc """
  Domain event emitted when a signaling server is unassigned from an
  application.

  `stream_id` is the signaling server's id — the event lands on that
  server's stream. `application_id` is the unassigned application, and
  `lock_version` the incremented version after the unassignment.
  """
  alias VideoConference.SignalingServerAdminPortal.SignalingServers.SignalingServer

  defstruct [:stream_id, :id, :application_id, :lock_version]

  @doc """
  Builds the event from the `%SignalingServer{}` after its
  `lock_version` bump and the unassigned application's id.
  """
  def new(%SignalingServer{} = signaling_server, application_id) do
    %__MODULE__{
      stream_id: signaling_server.id,
      id: signaling_server.id,
      application_id: application_id,
      lock_version: signaling_server.lock_version
    }
  end
end
