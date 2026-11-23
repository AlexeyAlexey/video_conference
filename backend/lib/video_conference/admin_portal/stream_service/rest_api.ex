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
  Calls the remote `available-countries` endpoint, returning the JSON
  array of country codes the application has assigned servers for.

    * `host` — the remote service's base URL (scheme, host, optional
      port), e.g. a registered app's `host`.
    * `api_key` — the decrypted `aak_` secret, sent as `X-API-Key`.
  """
  @spec available_countries(String.t(), String.t()) ::
          {:ok, term()} | {:error, term()} | {:error, pos_integer(), term()}
  def available_countries(host, api_key) when is_binary(api_key) do
    get(host, api_key, "#{@base_path}/available-countries", [])
  end

  @doc """
  Calls the remote `connection-info` endpoint with `country_codes` sent
  as repeated `country_codes` params, returning the JSON array of
  `%{country_code, url, cert_hash?}` entries.

  See `available_countries/2` for the `host` and `api_key` arguments.
  """
  @spec connection_info(String.t(), String.t(), [String.t()]) ::
          {:ok, term()} | {:error, term()} | {:error, pos_integer(), term()}
  def connection_info(host, api_key, country_codes)
      when is_binary(api_key) and is_list(country_codes) do
    params = for code <- country_codes, do: {:country_codes, code}

    get(host, api_key, "#{@base_path}/connection-info", params)
  end

  defp get(host, api_key, path, params) do
    host
    |> request(api_key)
    |> Req.get(url: path, params: params)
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
