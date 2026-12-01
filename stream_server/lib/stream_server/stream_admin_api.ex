defmodule StreamServer.StreamAdminAPI do
  require Logger

  alias StreamServer.Auth.AdminApiKey

  @public_key_path "/stream-server-admin/api/stream-server/public-key"

  def fetch_public_key(app_id, key_id) do
    get(@public_key_path, application_id: app_id, public_key_id: key_id)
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
          "stream admin request failed: status=#{response.status} body=#{inspect(response.body)}"
        )

        {:error, response}

      {:error, reason} ->
        Logger.error("stream admin request failed: #{inspect(reason)}")

        {:error, reason}
    end
  end

  defp base_url, do: System.fetch_env!("STREAM_ADMIN_URL")

  defp api_key, do: AdminApiKey.get()

  defp req_opts, do: Application.get_env(:stream_server, :stream_admin_req_opts, [])
end
