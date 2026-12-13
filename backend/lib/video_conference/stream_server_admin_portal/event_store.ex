defmodule VideoConference.StreamServerAdminPortal.EventStore do
  @moduledoc """
  Append-only event store for the stream server admin portal.

  A thin `use VideoConference.EventStore` wrapper binding this portal's
  repo and `:stream_server_admin_portal` config key. See
  `VideoConference.EventStore` for the store semantics.
  """

  use VideoConference.EventStore,
    repo: VideoConference.StreamServerAdminPortal.Repo,
    config: :stream_server_admin_portal
end
