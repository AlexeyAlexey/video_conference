defmodule VideoConference.SignalingServerAdminPortal.SignalingServers.SignalingServerRenamed do
  @moduledoc """
  Domain event emitted when a signaling server is renamed.

  `stream_id` is the signaling server's id — the event lands on that
  server's stream. `name` is the new name and `lock_version` the
  server's version after the rename.
  """
  alias VideoConference.SignalingServerAdminPortal.SignalingServers.SignalingServer

  defstruct [:stream_id, :id, :name, :lock_version]

  @doc """
  Builds the event from a `%SignalingServer{}`.
  """
  def new(%SignalingServer{} = signaling_server) do
    %__MODULE__{
      stream_id: signaling_server.id,
      id: signaling_server.id,
      name: signaling_server.name,
      lock_version: signaling_server.lock_version
    }
  end
end
