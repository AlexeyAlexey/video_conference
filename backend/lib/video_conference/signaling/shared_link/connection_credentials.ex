defmodule VideoConference.Signaling.SharedLink.ConnectionCredentials do
  @moduledoc """
  Mints the shared-link signaling credential: a `signaling_server_opts`
  map with the `ws://` socket endpoint `uri`, the `topic` to join, and
  the participant's join JWT as `token`. Missing or unusable signaling
  config fails closed as `{:error, :service_unavailable}`.
  """

  require Logger

  alias VideoConference.Signaling.AuthToken

  @topic_prefix "shared_link_conference:"

  def execute(link_id: link_id, participant_id: participant_id)
      when is_binary(link_id) and is_integer(participant_id) do
    with {:ok, url} <- signaling_url(),
         {:ok, jwt} <- join_token(link_id, participant_id) do
      {:ok,
       %{
         "signaling_server_opts" => %{
           "uri" => "#{url}/websocket",
           "topic" => "#{@topic_prefix}#{link_id}",
           "token" => jwt
         }
       }}
    end
  end

  defp join_token(link_id, participant_id) do
    %{
      topic_prefix: @topic_prefix,
      shared_link_id: link_id,
      participant_id: participant_id
    }
    |> AuthToken.generate_token()
    |> case do
      {:ok, jwt} ->
        {:ok, jwt}

      {:error, error} ->
        Logger.error("Failed to mint the signaling join token: #{inspect(error)}")
        {:error, :service_unavailable}
    end
  end

  defp signaling_url do
    case signaling_config()[:url] do
      url when is_binary(url) -> {:ok, url}
      _ -> {:error, :service_unavailable}
    end
  end

  defp signaling_config do
    Application.get_env(:video_conference, :signaling_server) || []
  end
end
