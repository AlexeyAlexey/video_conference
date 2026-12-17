defmodule VideoConference.Signaling.SharedLink.ConnectionCredentials do
  @moduledoc """
  Resolves the shared-link signaling credential — a `signaling_server_opts`
  map with the socket endpoint `uri`, the `topic` to join, and the
  participant's join JWT as `token` — by calling the remote
  `shared-link-connection-credentials` endpoint on the `self` signaling
  service app of the `shared_link_conference` channel.

  A remote 422 surfaces as an error detail string; a missing `self`
  app or enabled key, a transport failure, or a malformed response fails
  closed as `{:error, :service_unavailable}`.
  """

  require Logger

  alias VideoConference.AdminPortal.SignalingServices
  alias VideoConference.AdminPortal.SignalingServices.RestAPI

  @channel_name "shared_link_conference"

  def execute(link_id: link_id, participant_id: participant_id, country_code: country_code)
      when is_binary(link_id) and is_integer(participant_id) and is_binary(country_code) do
    with {:ok, host, secret} <- self_credential(),
         {:ok, opts} <-
           shared_link_connection_credentials(host, secret, link_id, participant_id, country_code) do
      {:ok, %{"signaling_server_opts" => opts}}
    end
  end

  defp self_credential do
    case SignalingServices.self_credential(@channel_name) do
      {:ok, host, secret} ->
        {:ok, host, secret}

      {:error, error} ->
        Logger.error("Failed to resolve the self signaling service credential: #{inspect(error)}")

        {:error, :service_unavailable}
    end
  end

  defp shared_link_connection_credentials(host, secret, link_id, participant_id, country_code) do
    params = %{
      country_code: country_code,
      shared_link_id: link_id,
      participant_id: participant_id
    }

    case RestAPI.shared_link_connection_credentials(host, secret, params) do
      {:ok, %{"uri" => uri, "topic" => topic, "token" => token}}
      when is_binary(uri) and is_binary(topic) and is_binary(token) ->
        {:ok, %{"uri" => uri, "topic" => topic, "token" => token}}

      {:error, 422, body} ->
        {:error, remote_error_detail(body)}

      {:ok, body} ->
        Logger.error("Malformed shared-link-connection-credentials response: #{inspect(body)}")

        {:error, :service_unavailable}

      error ->
        Logger.error("Shared-link-connection-credentials request failed: #{inspect(error)}")

        {:error, :service_unavailable}
    end
  end

  defp remote_error_detail(%{"errors" => %{"detail" => detail}}) when is_binary(detail),
    do: detail

  defp remote_error_detail(_body), do: "No signaling server available"
end
