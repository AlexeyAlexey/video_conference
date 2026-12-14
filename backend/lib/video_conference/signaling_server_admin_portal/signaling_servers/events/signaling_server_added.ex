defmodule VideoConference.SignalingServerAdminPortal.SignalingServers.SignalingServerAdded do
  @moduledoc """
  Domain event emitted when a signaling server is created.

  `stream_id` is the created signaling server's id — the event lands on
  that server's stream. The remaining fields snapshot the server's
  values at creation time; `lock_version` is always 1.
  """
  alias VideoConference.SignalingServerAdminPortal.SignalingServers.SignalingServer

  defstruct [
    :stream_id,
    :id,
    :name,
    :description,
    :host,
    :country,
    :settings,
    :lock_version
  ]

  @doc """
  Builds the event from a `%SignalingServer{}`.
  """
  def new(%SignalingServer{} = signaling_server) do
    %__MODULE__{
      stream_id: signaling_server.id,
      id: signaling_server.id,
      name: signaling_server.name,
      description: signaling_server.description,
      host: signaling_server.host,
      country: signaling_server.country,
      settings: signaling_server.settings,
      lock_version: signaling_server.lock_version
    }
  end
end
