defmodule VideoConference.Streaming.ConnectionInfo do
  @moduledoc """
  Resolves the stream servers a set of `keys` should connect to by
  calling the remote `connection-info` endpoint on the `self` stream
  service app.

  Returns `{:ok, entries, signing_parameters}` — the resolved entries
  plus the self app's signing parameters the caller needs to mint auth
  tokens. A remote 422 surfaces as an error detail string; a missing
  `self` credential or signing key, a transport failure, or any other
  remote error fails closed as `{:error, :service_unavailable}`.
  """

  require Logger

  alias VideoConference.AdminPortal.StreamService
  alias VideoConference.AdminPortal.StreamService.RestAPI

  def execute(keys) when is_list(keys) do
    with {:ok, host, secret} <- self_credential(),
         {:ok, signing_parameters} <- self_signing_parameters(),
         {:ok, entries} <- connection_info(host, secret, keys) do
      {:ok, entries, signing_parameters}
    end
  end

  defp self_credential do
    case StreamService.self_credential() do
      {:ok, host, secret} ->
        {:ok, host, secret}

      {:error, error} ->
        Logger.error("Failed to resolve the self stream service credential: #{inspect(error)}")
        {:error, :service_unavailable}
    end
  end

  defp self_signing_parameters do
    case StreamService.self_signing_parameters() do
      {:ok, signing_parameters} ->
        {:ok, signing_parameters}

      {:error, error} ->
        Logger.error("Failed to resolve the self app signing parameters: #{inspect(error)}")
        {:error, :service_unavailable}
    end
  end

  defp connection_info(host, secret, keys) do
    case RestAPI.connection_info(host, secret, keys) do
      {:ok, entries} when is_list(entries) ->
        {:ok, entries}

      {:error, 422, body} ->
        {:error, remote_error_detail(body)}

      error ->
        Logger.error("Connection info request failed: #{inspect(error)}")
        {:error, :service_unavailable}
    end
  end

  defp remote_error_detail(%{"errors" => %{"detail" => detail}}) when is_binary(detail),
    do: detail

  defp remote_error_detail(_body), do: "No stream server available"
end
