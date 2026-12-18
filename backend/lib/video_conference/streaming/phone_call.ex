defmodule VideoConference.Streaming.PhoneCall do
  @moduledoc """
  Facade for phone-call stream credentials.
  """

  alias VideoConference.Streaming.PhoneCall.ConnectionCredentials

  def connection_credentials(
        phone_call_id: phone_call_id,
        country_code: country_code,
        participant_id: participant_id,
        stream_types: stream_types
      )
      when is_binary(country_code) and is_integer(participant_id) and
             is_list(stream_types) do
    ConnectionCredentials.execute(
      phone_call_id: phone_call_id,
      country_code: country_code,
      participant_id: participant_id,
      stream_types: stream_types
    )
  end
end
