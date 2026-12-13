defmodule VideoConference.EventStore.ListenersSupervisor do
  @moduledoc """
  Shared implementation and `use` macro for per-portal event store
  listener supervisors.

  Each portal declares a thin `DynamicSupervisor` module holding one
  `EventStore.ListenerRunner` per configured listener module:

      defmodule VideoConference.SomePortal.EventStore.ListenersSupervisor do
        use VideoConference.EventStore.ListenersSupervisor,
          event_store: VideoConference.SomePortal.EventStore
      end

  The generated supervisor registers under its own module name and
  reads its `event_listeners` from the store's app-env config key, so
  each portal starts and owns only its own listeners.

  Runners are `:temporary` children: a runner that exhausts its retry
  budget marks its row `failed` and halts — and must *stay* down until
  the store's `resume_listener/1` starts it again.
  """

  alias VideoConference.EventStore.ListenerRunner

  defmacro __using__(opts) do
    quote bind_quoted: [opts: opts] do
      use DynamicSupervisor

      @event_store Keyword.fetch!(opts, :event_store)

      def start_link(init_arg \\ []) do
        DynamicSupervisor.start_link(__MODULE__, init_arg, name: __MODULE__)
      end

      @impl true
      def init(_init_arg) do
        DynamicSupervisor.init(strategy: :one_for_one)
      end

      @doc """
      Starts a runner for every listener module named in the
      `:event_listeners` option of this portal's
      `config :video_conference, <config_key>`.

      Listeners whose persisted `event_listeners` status is `"failed"`
      refuse to start (their runner returns `:ignore`).
      """
      def start_configured_listeners do
        VideoConference.EventStore.ListenersSupervisor.start_configured_listeners(
          __MODULE__,
          @event_store
        )
      end

      @doc """
      Returns the listener module from the `:event_listeners` option of
      this portal's `config :video_conference, <config_key>` whose
      declared `name` matches, or `nil`.
      """
      def configured_listener(name) do
        VideoConference.EventStore.ListenersSupervisor.configured_listener(
          @event_store,
          name
        )
      end
    end
  end

  @doc false
  def start_configured_listeners(supervisor, store) do
    for module <- configured_listeners(store) do
      DynamicSupervisor.start_child(supervisor, {ListenerRunner, {store, module}})
    end
  end

  @doc false
  def configured_listener(store, name) do
    Enum.find(configured_listeners(store), fn module ->
      module.__listener__().name == name
    end)
  end

  defp configured_listeners(store) do
    :video_conference
    |> Application.get_env(store.__event_store__().config_key, [])
    |> Keyword.get(:event_listeners, [])
  end
end
