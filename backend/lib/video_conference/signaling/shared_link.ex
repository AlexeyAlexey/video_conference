defmodule VideoConference.Signaling.SharedLink do
  @moduledoc """
  Facade for shared-link signaling credentials.
  """

  alias VideoConference.Signaling.SharedLink.ConnectionCredentials

  def connection_credentials(
        link_id: link_id,
        participant_id: participant_id,
        country_code: country_code
      )
      when is_binary(link_id) and is_integer(participant_id) and is_binary(country_code) do
    ConnectionCredentials.execute(
      link_id: link_id,
      participant_id: participant_id,
      country_code: country_code
    )
  end
end
