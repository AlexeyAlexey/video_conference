defmodule VideoConference.SignalingServerAdminPortal.SignalingServers.SignalingServerCountryUpdated do
  @moduledoc """
  Domain event emitted when a signaling server's country is updated.

  `stream_id` is the signaling server's id — the event lands on that
  server's stream. `country` is the new country code and `lock_version`
  the server's version after the update.
  """
  alias VideoConference.SignalingServerAdminPortal.SignalingServers.SignalingServer

  defstruct [:stream_id, :id, :country, :lock_version]

  @doc """
  Builds the event from a `%SignalingServer{}`.
  """
  def new(%SignalingServer{} = signaling_server) do
    %__MODULE__{
      stream_id: signaling_server.id,
      id: signaling_server.id,
      country: signaling_server.country,
      lock_version: signaling_server.lock_version
    }
  end
end
