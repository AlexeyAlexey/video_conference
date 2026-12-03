defmodule VideoConference.TelephoneSwitchboard.ConnectionCredentials do
  @stream_type ["video", "audio", "event"]

  alias VideoConference.TelephoneSwitchboard.AuthToken

  def for(
        connection_type: "conference" = connection_type,
        stream_type: stream_type,
        conference_id: conference_id,
        participant_id: participant_id,
        uri: uri,
        cert_hash: cert_hash,
        signing_parameters: signing_parameters
      )
      when stream_type in @stream_type and is_integer(participant_id) and is_binary(uri) do
    token_params = %{
      room_id: "#{connection_type}/#{stream_type}/#{conference_id}",
      participant_id: participant_id,
      stream_type: stream_type,
      custom_params: %{
        "connection_type" => connection_type,
        "stream_type" => stream_type
      }
    }

    {:ok,
     %{
       "switchboard_#{stream_type}_uri" =>
         "#{uri}/#{stream_type}?auth_token=#{switchboard_auth_token(token_params, signing_parameters)}",
       "switchboard_#{stream_type}_server_cert_hash" => cert_hash
     }}
  end

  def for(
        connection_type: "phone_call" = connection_type,
        stream_type: stream_type,
        from_host_id: from_host_id,
        from: from,
        to_host_id: to_host_id,
        to: to,
        phone_call_id: phone_call_id,
        called_at: called_at,
        direction: direction,
        host: host,
        uri: uri,
        cert_hash: cert_hash,
        signing_parameters: signing_parameters
      )
      when stream_type in @stream_type and is_binary(host) and is_integer(from) and is_integer(to) and
             is_integer(called_at) and is_binary(uri) do
    participant_id = if direction == "outcome", do: from, else: to

    token_params = %{
      room_id: "#{connection_type}/#{stream_type}/#{called_at}/#{phone_call_id}",
      participant_id: participant_id,
      host: host,
      stream_type: stream_type,
      custom_params: %{
        "connection_type" => connection_type,
        "stream_type" => stream_type,
        "from_host_id" => from_host_id,
        "from" => from,
        "to_host_id" => to_host_id,
        "to" => to,
        "direction" => direction,
        "called_at" => called_at,
        "phone_call_id" => phone_call_id
      }
    }

    {:ok,
     %{
       "switchboard_#{stream_type}_uri" =>
         "#{uri}/#{stream_type}?auth_token=#{switchboard_auth_token(token_params, signing_parameters)}",
       "switchboard_#{stream_type}_server_cert_hash" => cert_hash
     }}
  end

  def for(
        connection_type: _connection_type,
        stream_type: stream_type,
        conference_id: _conference_id,
        participant_id: _participant_id,
        uri: _uri,
        cert_hash: _cert_hash,
        signing_parameters: _signing_parameters
      )
      when stream_type not in @stream_type do
    {:error, "stream_type_format_is_wrong"}
  end

  defp switchboard_auth_token(
         params,
         %{application_id: _, key_id: _, private_key: _, algorithm: _} = signing_parameters
       )
       when is_map(params) do
    {:ok, auth_token} = AuthToken.generate_token(params, signing_parameters)
    auth_token
  end
end
