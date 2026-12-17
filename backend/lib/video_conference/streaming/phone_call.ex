defmodule VideoConference.Streaming.PhoneCall do
  @moduledoc """
  Facade for phone-call stream credentials.
  """

  alias VideoConference.Streaming.PhoneCall.ConnectionCredentials

  def connection_credentials(
        phone_call_id: phone_call_id,
        called_at: called_at,
        country_code: country_code,
        from_host_id: from_host_id,
        from: from,
        to_host_id: to_host_id,
        to: to,
        direction: direction,
        stream_types: stream_types
      )
      when is_binary(country_code) and is_binary(direction) and is_integer(called_at) and
             is_integer(from) and is_integer(to) and is_list(stream_types) do
    ConnectionCredentials.execute(
      phone_call_id: phone_call_id,
      called_at: called_at,
      country_code: country_code,
      from_host_id: from_host_id,
      from: from,
      to_host_id: to_host_id,
      to: to,
      direction: direction,
      stream_types: stream_types
    )
  end
end
