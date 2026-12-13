defmodule VideoConference.EventStore.ListenerRunner do
  @moduledoc """
  One supervised process per event store listener.

  Each runner is started with a `{store_module, listener_module}` tuple:
  `store_module` is a portal's `use VideoConference.EventStore` module
  whose `__event_store__/0` config supplies the repo, poll interval, and
  `get_events/2`; `listener_module` is a `use
  VideoConference.EventStore.Listener` module providing the declaration
  and `handle_event/1`. The runner registers under `name:
  listener_module`.

  On start it upserts the listener's `event_listeners` row (metadata
  comes from `listener_module.__listener__/0`, the row carries the
  durable cursor and status) and refuses to start while the persisted
  status is `"failed"`. It then polls `store_module.get_events/2` for
  the declared event types after `last_seen_seq`, dispatches each
  decoded event struct to `listener_module.handle_event/1` in ascending
  `seq` order, and advances the durable cursor after every acknowledged
  event.

  A failed event is retried with exponential backoff (`backoff * 2^(n-1)`
  capped at `max_backoff`); raised exceptions are rescued and treated as
  failures. When the retry budget is exhausted the row is marked
  `"failed"` with `last_error` and the runner halts — children are
  `:temporary`, so it stays down until the store's `resume_listener/1`.
  """
  use GenServer

  require Logger

  alias VideoConference.EventStore.ListenerState

  @poll_interval 1_000

  def start_link({store, module}) do
    GenServer.start_link(__MODULE__, {store, module}, name: module)
  end

  def child_spec({store, module}) do
    %{
      id: {__MODULE__, module},
      start: {__MODULE__, :start_link, [{store, module}]},
      restart: :temporary
    }
  end

  @impl true
  def init({store, module}) do
    config = module.__listener__()

    case upsert_listener(store, config) do
      {:ok, %ListenerState{status: "failed"}} ->
        :ignore

      {:ok, listener} ->
        state = %{
          store: store,
          module: module,
          config: config,
          listener: listener,
          cursor: listener.last_seen_seq
        }

        {:ok, state, {:continue, :poll}}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:stop, {:invalid_listener, changeset}}
    end
  end

  @impl true
  def handle_continue(:poll, state), do: poll(state)

  @impl true
  def handle_info(:poll, state), do: poll(state)

  defp poll(state) do
    case drain(state) do
      {:ok, state} ->
        Process.send_after(self(), :poll, poll_interval(state.store))
        {:noreply, state}

      {:failed, state} ->
        {:stop, :normal, state}
    end
  end

  defp drain(state) do
    state.config.events
    |> fetch_events(state.store, state.cursor)
    |> Enum.reduce_while({:ok, state}, fn event, {:ok, acc} ->
      case deliver(acc, event) do
        {:ok, acc} -> {:cont, {:ok, acc}}
        {:failed, acc} -> {:halt, {:failed, acc}}
      end
    end)
  end

  defp fetch_events(event_types, store, cursor) do
    store.get_events(event_types, cursor)
  rescue
    exception ->
      Logger.error(
        "event listener poll failed: " <>
          Exception.format(:error, exception, __STACKTRACE__)
      )

      []
  end

  defp deliver(state, event), do: deliver_attempt(state, event, 1)

  defp deliver_attempt(state, event, attempt) do
    case safe_handle(state.module, event.payload) do
      :ok ->
        {:ok, advance_cursor(state, event.seq)}

      {:error, reason} ->
        if attempt > state.config.retries do
          {:failed, mark_failed(state, event, reason)}
        else
          Process.sleep(backoff_delay(state.config, attempt))
          deliver_attempt(state, event, attempt + 1)
        end
    end
  end

  defp safe_handle(module, event) do
    module.handle_event(event)
  rescue
    exception -> {:error, Exception.format(:error, exception, __STACKTRACE__)}
  catch
    kind, reason -> {:error, Exception.format(kind, reason, __STACKTRACE__)}
  else
    :ok -> :ok
    {:error, reason} -> {:error, inspect(reason)}
    other -> {:error, inspect({:unexpected_return, other})}
  end

  defp backoff_delay(config, attempt) do
    min(config.backoff * Integer.pow(2, attempt - 1), config.max_backoff)
  end

  defp advance_cursor(state, seq) do
    listener =
      state.listener
      |> ListenerState.changeset(%{last_seen_seq: seq})
      |> repo(state).update!()

    %{state | listener: listener, cursor: seq}
  end

  defp mark_failed(state, event, reason) do
    Logger.warning(
      "event listener #{state.config.name} marked failed on event seq #{event.seq}: #{reason}"
    )

    listener =
      state.listener
      |> ListenerState.changeset(%{
        status: "failed",
        last_error: "seq #{event.seq}: #{reason}"
      })
      |> repo(state).update!()

    %{state | listener: listener}
  end

  defp upsert_listener(store, config) do
    %ListenerState{}
    |> ListenerState.changeset(%{name: config.name, description: config.description})
    |> store.__event_store__().repo.insert(
      on_conflict: [set: [description: config.description]],
      conflict_target: :name,
      returning: true
    )
  end

  defp repo(state), do: state.store.__event_store__().repo

  defp poll_interval(store) do
    :video_conference
    |> Application.get_env(store.__event_store__().config_key, [])
    |> Keyword.get(:event_listener_poll_interval, @poll_interval)
  end
end
