defmodule VideoConference.SignalingServerAdminPortal.SignalingServers.SignalingServerApplication do
  @moduledoc """
  Join schema assigning a signaling server to an application.

  Rows are deleted automatically when either side is removed
  (`on_delete: :delete_all` foreign keys), and the
  `(signaling_server_id, application_id)` pair is unique.
  """
  use Ecto.Schema

  alias VideoConference.SignalingServerAdminPortal.Applications.Application
  alias VideoConference.SignalingServerAdminPortal.SignalingServers.SignalingServer

  @primary_key false
  @foreign_key_type :binary_id
  schema "signaling_server_applications" do
    belongs_to :signaling_server, SignalingServer
    belongs_to :application, Application
  end
end
