defmodule VideoConference.Streaming.SharedLink do
  @moduledoc """
  Facade for shared-link stream credentials.
  """

  alias VideoConference.Streaming.SharedLink.ConnectionCredentials

  def connection_credentials(
        link_id: link_id,
        country_code: country_code,
        stream_types: stream_types,
        participant_id: participant_id
      )
      when is_binary(link_id) and is_binary(country_code) and is_list(stream_types) and
             is_integer(participant_id) do
    ConnectionCredentials.execute(
      link_id: link_id,
      country_code: country_code,
      stream_types: stream_types,
      participant_id: participant_id
    )
  end
end
