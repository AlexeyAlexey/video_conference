defmodule StreamServer.WebtransportListener do
  @moduledoc """
  Supervision wrapper for a `:webtransport` listener.

  `:webtransport.start_listener/2` returns an unlinked, registered process,
  so it cannot sit in the supervision tree directly. This GenServer starts
  the listener, monitors it, and stops non-normally when it dies so the
  supervisor restarts it.
  """
  use GenServer

  require Logger

  @name __MODULE__

  def start_link(opts) do
    GenServer.start_link(__MODULE__, opts)
  end

  @impl true
  def init(opts) do
    case :webtransport.start_listener(@name, opts) do
      {:ok, pid} ->
        Process.monitor(pid)
        {:ok, %{listener: pid}}

      {:error, reason} ->
        {:stop, reason}
    end
  end

  @impl true
  def handle_info({:DOWN, _ref, :process, pid, reason}, %{listener: pid} = state) do
    Logger.error("webtransport listener died: #{inspect(reason)}")

    {:stop, {:listener_down, reason}, state}
  end

  def handle_info(_msg, state) do
    {:noreply, state}
  end

  @impl true
  def terminate(_reason, _state) do
    :webtransport.stop_listener(@name)

    :ok
  end
end
