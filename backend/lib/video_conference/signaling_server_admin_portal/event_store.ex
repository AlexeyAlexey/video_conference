defmodule VideoConference.SignalingServerAdminPortal.EventStore do
  @moduledoc """
  Append-only event store for the signaling server admin portal.

  A thin `use VideoConference.EventStore` wrapper binding this portal's
  repo and `:signaling_server_admin_portal` config key. See
  `VideoConference.EventStore` for the store semantics.
  """

  use VideoConference.EventStore,
    repo: VideoConference.SignalingServerAdminPortal.Repo,
    config: :signaling_server_admin_portal
end
