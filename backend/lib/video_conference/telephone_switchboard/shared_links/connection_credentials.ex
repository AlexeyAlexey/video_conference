defmodule VideoConference.TelephoneSwitchboard.SharedLinks.ConnectionCredentials do
  @moduledoc """
  Provides conference credentials for a shared link: resolves the
  link by `link_id`, enforces its password requirement when one is
  set, and merges the stream credentials from `Streaming.SharedLink`
  with the signaling credentials from `Signaling.SharedLink` into the
  response envelope.
  """

  alias VideoConference.Signaling
  alias VideoConference.Streaming
  alias VideoConference.TelephoneSwitchboard.SharedLinks
  alias VideoConference.TelephoneSwitchboard.SharedLinks.SharedLink

  def execute(link_id: link_id, password: password, stream_types: stream_types)
      when is_binary(link_id) and is_binary(password) do
    with {:ok, shared_link} <- SharedLinks.one_by(link_id: link_id),
         :ok <- check_password_if_required(shared_link, password),
         {:ok, credentials} <-
           provide_credentials(shared_link, link_id: link_id, stream_types: stream_types) do
      {:ok, credentials}
    end
  end

  def execute(link_id: link_id, stream_types: stream_types)
      when is_binary(link_id) do
    with {:ok, shared_link} <- SharedLinks.one_by(link_id: link_id),
         :ok <- check_password_if_required(shared_link),
         {:ok, credentials} <-
           provide_credentials(shared_link, link_id: link_id, stream_types: stream_types) do
      {:ok, credentials}
    end
  end

  defp provide_credentials(%SharedLink{} = shared_link,
         link_id: link_id,
         stream_types: stream_types
       )
       when is_list(stream_types) do
    # TODO: use proper participant id
    participant_id = System.unique_integer([:positive, :monotonic])
    country_code = link_country(shared_link)

    with {:ok, credentials} <-
           Streaming.SharedLink.connection_credentials(
             link_id: link_id,
             country_code: country_code,
             stream_types: stream_types,
             participant_id: participant_id
           ),
         {:ok, signaling_credentials} <-
           Signaling.SharedLink.connection_credentials(
             link_id: link_id,
             participant_id: participant_id,
             country_code: country_code
           ) do
      {:ok,
       credentials
       |> Map.put("participant_id", participant_id)
       |> Map.merge(signaling_credentials)}
    end
  end

  # The shared link's stored country is the single source of the
  # resolution country; a link with no country set resolves the "any"
  # wildcard over the whole assigned pool.
  defp link_country(%SharedLink{} = shared_link), do: SharedLink.country(shared_link)

  defp check_password_if_required(%SharedLink{} = shared_link, password)
       when is_binary(password) do
    if SharedLink.password_required(shared_link) do
      if SharedLink.valid_password?(shared_link, password),
        do: :ok,
        else: {:error, "invalid password"}
    else
      :ok
    end
  end

  defp check_password_if_required(%SharedLink{} = shared_link) do
    if SharedLink.password_required(shared_link) do
      {:error, "requires password"}
    else
      :ok
    end
  end
end
