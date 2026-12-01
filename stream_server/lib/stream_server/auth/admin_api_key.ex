defmodule StreamServer.Auth.AdminApiKey do
  @moduledoc """
  Holds the `X-API-Key` secret `StreamServer.StreamAdminAPI` sends to
  the stream server admin portal.

  The source is resolved once at boot:

    * `STREAM_ADMIN_API_KEY_FILE` — path to a file containing the
      secret. The file is re-read every `refresh_interval` (10s by
      default), so the key rotates by rewriting the file — no restart
      and no `EnvironmentFile` reload needed.
    * `STREAM_ADMIN_API_KEY` — static secret in the environment.

  The current value lives in `:persistent_term`, so `get/1` is safe to
  call from any process. A failed file read keeps the previous key —
  a half-written or missing file never degrades the running server.
  """

  use GenServer

  require Logger

  @file_env "STREAM_ADMIN_API_KEY_FILE"
  @key_env "STREAM_ADMIN_API_KEY"
  @refresh_ms 10_000

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, __MODULE__))
  end

  @doc """
  Returns the current admin API key for `scope`.
  """
  def get(scope \\ __MODULE__), do: :persistent_term.get(term_key(scope))

  @impl true
  def init(opts) do
    scope = Keyword.get(opts, :scope, __MODULE__)
    source = Keyword.get(opts, :source) || source_from_env()

    :persistent_term.put(term_key(scope), read_source!(source))

    case source do
      {:file, _path} ->
        interval = Keyword.get(opts, :refresh_interval, @refresh_ms)
        {:ok, %{scope: scope, source: source, interval: interval}, interval}

      {:env, _name} ->
        {:ok, %{scope: scope, source: source, interval: nil}}
    end
  end

  @impl true
  def handle_info(:timeout, %{source: {:file, path}} = state) do
    case File.read(path) do
      {:ok, content} ->
        case String.trim(content) do
          "" ->
            Logger.warning("#{@file_env} file #{path} is empty; keeping the previous key")

          key ->
            :persistent_term.put(term_key(state.scope), key)
        end

      {:error, reason} ->
        Logger.warning(
          "#{@file_env} file #{path} cannot be read: #{inspect(reason)}; " <>
            "keeping the previous key"
        )
    end

    {:noreply, state, state.interval}
  end

  def handle_info(_message, %{interval: nil} = state), do: {:noreply, state}
  def handle_info(_message, state), do: {:noreply, state, state.interval}

  defp source_from_env do
    case System.get_env(@file_env) do
      path when is_binary(path) and path != "" -> {:file, path}
      _ -> {:env, @key_env}
    end
  end

  defp read_source!({:file, path}) do
    case File.read!(path) |> String.trim() do
      "" -> raise "#{@file_env} file #{path} is empty"
      key -> key
    end
  end

  defp read_source!({:env, name}), do: System.fetch_env!(name)

  defp term_key(scope), do: {__MODULE__, scope}
end
