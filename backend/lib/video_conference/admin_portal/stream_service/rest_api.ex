defmodule VideoConference.AdminPortal.StreamService.RestAPI do
  @moduledoc """
  REST client for the remote stream service application API.

  Calls `{host}/stream-server-admin/api/application/*` with the `aak_`
  secret sent as the `X-API-Key` header. Remote responses are mapped to
  `{:ok, body}` on 2xx and `{:error, status, body}` otherwise —
  400/401/422 responses do not raise. A transport failure returns
  `{:error, exception}`.

  For tests, `Application.get_env(:video_conference, :stream_service_rest_api)`
  is merged into the `Req` options, e.g. `plug: fn conn -> ... end` to
  stub the remote service.
  """

  @base_path "/stream-server-admin/api/application"

  @doc """
  Calls the remote `connection-credentials` endpoint with `params`
  sent as a JSON body (`%{keys: keys, participant_id: participant_id}`
  — `keys` a list of `%{key, country_code, stream_type}` entries),
  returning the JSON array of `%{key, country_code, stream_type, uri,
  cert_hash?, token}` entries.

    * `host` — the remote service's base URL (scheme, host, optional
      port), e.g. a registered app's `host`.
    * `api_key` — the decrypted `aak_` secret, sent as `X-API-Key`.
  """
  @spec connection_credentials(String.t(), String.t(), map()) ::
          {:ok, term()} | {:error, term()} | {:error, pos_integer(), term()}
  def connection_credentials(host, api_key, params)
      when is_binary(api_key) and is_map(params) do
    post(host, api_key, "#{@base_path}/connection-credentials", params)
  end

  defp post(host, api_key, path, params) do
    host
    |> request(api_key)
    |> Req.post(url: path, json: params)
    |> map_response()
  end

  defp request(host, api_key) do
    [base_url: host, retry: false]
    |> Keyword.merge(Application.get_env(:video_conference, :stream_service_rest_api, []))
    |> Req.new()
    |> Req.Request.put_header("x-api-key", api_key)
  end

  defp map_response({:ok, %Req.Response{status: status, body: body}})
       when status in 200..299,
       do: {:ok, body}

  defp map_response({:ok, %Req.Response{status: status, body: body}}),
    do: {:error, status, body}

  defp map_response({:error, exception}), do: {:error, exception}
end
