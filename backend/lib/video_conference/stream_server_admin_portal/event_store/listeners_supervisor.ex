defmodule VideoConference.StreamServerAdminPortal.EventStore.ListenersSupervisor do
  @moduledoc """
  `DynamicSupervisor` holding one `EventStore.ListenerRunner` per
  listener configured under `:stream_server_admin_portal`'s
  `:event_listeners`.
  """

  use VideoConference.EventStore.ListenersSupervisor,
    event_store: VideoConference.StreamServerAdminPortal.EventStore
end
