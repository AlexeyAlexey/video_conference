defmodule SignalingServer.SignalingAdminAPI do
  require Logger

  @public_key_path "/signaling-server-admin/api/signaling-server/public-key"

  def fetch_public_key(key_id) do
    get(@public_key_path, public_key_id: key_id)
  end

  defp get(path, params) do
    opts =
      [
        url: base_url() <> path,
        params: params,
        headers: [{"x-api-key", api_key()}]
      ]
      |> Keyword.merge(req_opts())

    case Req.get(opts) do
      {:ok, %{status: 200, body: body}} ->
        {:ok, body}

      {:ok, response} ->
        Logger.error(
          "signaling admin request failed: status=#{response.status} body=#{inspect(response.body)}"
        )

        {:error, response}

      {:error, reason} ->
        Logger.error("signaling admin request failed: #{inspect(reason)}")

        {:error, reason}
    end
  end

  defp base_url, do: Application.fetch_env!(:signaling_server, :signaling_admin_url)

  defp api_key, do: Application.fetch_env!(:signaling_server, :signaling_admin_api_key)

  defp req_opts, do: Application.get_env(:signaling_server, :signaling_admin_req_opts, [])
end
