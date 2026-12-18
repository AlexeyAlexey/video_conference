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
  Calls the remote `connection-info` endpoint with `keys` sent as a
  JSON body (`%{keys: keys}` — a list of `%{key, country_code}`
  entries), returning the JSON array of `%{key, country_code, url,
  cert_hash?}` entries.

  See `available_countries/2` for the `host` and `api_key` arguments.
  """
  @spec connection_info(String.t(), String.t(), [map()]) ::
          {:ok, term()} | {:error, term()} | {:error, pos_integer(), term()}
  def connection_info(host, api_key, keys)
      when is_binary(api_key) and is_list(keys) do
    post(host, api_key, "#{@base_path}/connection-info", %{keys: keys})
  end

  @doc """
  Calls the remote `connection-credentials` endpoint with `params`
  sent as a JSON body (`%{keys: keys, participant_id: participant_id}`
  — `keys` a list of `%{key, country_code, stream_type}` entries),
  returning the JSON array of `%{key, country_code, stream_type, uri,
  cert_hash?, token}` entries.

  See `available_countries/2` for the `host` and `api_key` arguments.
  """
  @spec connection_credentials(String.t(), String.t(), map()) ::
          {:ok, term()} | {:error, term()} | {:error, pos_integer(), term()}
  def connection_credentials(host, api_key, params)
      when is_binary(api_key) and is_map(params) do
    post(host, api_key, "#{@base_path}/connection-credentials", params)
  end

  @doc """
  Calls the remote `public-keys/add` endpoint with `params` sent as a
  JSON body (`public_key`, `algorithm`, `enabled`, `external_id`,
  optional `name`/`description`), returning the response body carrying
  the remote `key_id`. Idempotent on `external_id`.

  See `available_countries/2` for the `host` and `api_key` arguments.
  """
  @spec add_public_key(String.t(), String.t(), map()) ::
          {:ok, term()} | {:error, term()} | {:error, pos_integer(), term()}
  def add_public_key(host, api_key, params) when is_binary(api_key) and is_map(params) do
    post(host, api_key, "#{@base_path}/public-keys/add", params)
  end

  @doc """
  Calls the remote `public-keys/enable` endpoint for `key_id`
  (idempotent). See `available_countries/2` for the `host` and
  `api_key` arguments.
  """
  @spec enable_public_key(String.t(), String.t(), String.t()) ::
          {:ok, term()} | {:error, term()} | {:error, pos_integer(), term()}
  def enable_public_key(host, api_key, key_id) when is_binary(api_key) do
    post(host, api_key, "#{@base_path}/public-keys/enable", %{key_id: key_id})
  end

  @doc """
  Calls the remote `public-keys/disable` endpoint for `key_id`
  (idempotent). See `available_countries/2` for the `host` and
  `api_key` arguments.
  """
  @spec disable_public_key(String.t(), String.t(), String.t()) ::
          {:ok, term()} | {:error, term()} | {:error, pos_integer(), term()}
  def disable_public_key(host, api_key, key_id) when is_binary(api_key) do
    post(host, api_key, "#{@base_path}/public-keys/disable", %{key_id: key_id})
  end

  @doc """
  Calls the remote `public-keys/get` endpoint for `key_id` with
  `key_id` sent as a query param, returning the response body carrying
  the remote key record. See `available_countries/2` for the `host`
  and `api_key` arguments.
  """
  @spec get_public_key(String.t(), String.t(), String.t()) ::
          {:ok, term()} | {:error, term()} | {:error, pos_integer(), term()}
  def get_public_key(host, api_key, key_id) when is_binary(api_key) do
    get(host, api_key, "#{@base_path}/public-keys/get", key_id: key_id)
  end

  @doc """
  Calls the remote `public-keys/remove` endpoint for `key_id`. See
  `available_countries/2` for the `host` and `api_key` arguments.
  """
  @spec remove_public_key(String.t(), String.t(), String.t()) ::
          {:ok, term()} | {:error, term()} | {:error, pos_integer(), term()}
  def remove_public_key(host, api_key, key_id) when is_binary(api_key) do
    post(host, api_key, "#{@base_path}/public-keys/remove", %{key_id: key_id})
  end

  defp get(host, api_key, path, params) do
    host
    |> request(api_key)
    |> Req.get(url: path, params: params)
    |> map_response()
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
