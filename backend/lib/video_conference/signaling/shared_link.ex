defmodule VideoConference.Signaling.SharedLink do
  @moduledoc """
  Facade for shared-link signaling credentials.
  """

  alias VideoConference.Signaling.SharedLink.ConnectionCredentials

  def connection_credentials(link_id: link_id, participant_id: participant_id)
      when is_binary(link_id) and is_integer(participant_id) do
    ConnectionCredentials.execute(link_id: link_id, participant_id: participant_id)
  end
end
