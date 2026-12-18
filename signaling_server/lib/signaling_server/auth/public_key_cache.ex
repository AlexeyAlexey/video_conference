defmodule SignalingServer.Auth.PublicKeyCache do
  use GenServer

  @table __MODULE__
  @ttl_ms 60_000

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, nil, name: __MODULE__)
  end

  @impl true
  def init(_) do
    :ets.new(@table, [:named_table, :public, :set, read_concurrency: true])

    {:ok, nil}
  end

  def lookup(kid) do
    case :ets.lookup(@table, kid) do
      [{^kid, key, algorithm, fetched_at}] ->
        if System.monotonic_time(:millisecond) - fetched_at < @ttl_ms do
          {:ok, key, algorithm}
        else
          :ets.delete(@table, kid)
          :error
        end

      [] ->
        :error
    end
  end

  def put(kid, key, algorithm) do
    :ets.insert(@table, {kid, key, algorithm, System.monotonic_time(:millisecond)})

    :ok
  end
end
