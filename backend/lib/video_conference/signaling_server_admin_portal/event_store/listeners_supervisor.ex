defmodule VideoConference.SignalingServerAdminPortal.EventStore.ListenersSupervisor do
  @moduledoc """
  `DynamicSupervisor` holding one `EventStore.ListenerRunner` per
  listener configured under `:signaling_server_admin_portal`'s
  `:event_listeners`.
  """

  use VideoConference.EventStore.ListenersSupervisor,
    event_store: VideoConference.SignalingServerAdminPortal.EventStore
end
