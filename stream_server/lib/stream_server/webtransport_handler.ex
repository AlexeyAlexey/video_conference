defmodule StreamServer.WebtransportHandler do
  @moduledoc """
  `:webtransport_handler` implementation — one callback-driven state
  machine per session (replaces the old `ConnectionHandler` GenServer +
  per-stream `StreamHandler` GenServers).

  Session state tracks the authenticated room/participant data plus a
  `streams` map of per-stream `package_handler` buffers keyed by stream id.
  Sends happen only through returned actions: the `webtransport:*` API
  functions are `gen_statem` calls on the session process and would
  deadlock on self if invoked inside a callback.
  """
  @behaviour :webtransport_handler

  require Logger

  alias StreamServer.AuthUserConnection
  alias StreamServer.SessionParameters
  alias StreamServer.PackageStreamHandler.Package, as: PackageHandler
  alias StreamServer.PackageStreamHandler.PackageEncoder

  @impl true
  def init(session, request, _opts) do
    with {:ok, %{params: params}} <- SessionParameters.parse(request) do
      case AuthUserConnection.auth(params["auth_token"]) do
        {:ok,
         %{
           room_id: room_id,
           application_id: application_id,
           participant_id: participant_id,
           stream_type: stream_type,
           custom_params: custom_params
         }} ->
          state = %{
            session: session,
            room_id: application_id <> "/" <> room_id,
            application_id: application_id,
            participant_id: participant_id,
            stream_type: stream_type,
            custom_params: custom_params,
            streams: %{}
          }

          Logger.info("Connected: participant id: #{participant_id}; room_id: #{room_id}")

          :ok = PubSub.subscribe(self(), state.room_id)

          {:ok, state}

        {:error, msg} ->
          Logger.error(msg)

          {:error, %{error: msg}}
      end
    else
      error ->
        inspect(error)
        |> Logger.error()

        {:error, %{error: error}}
    end
  end

  @impl true
  def origin_check(_headers, _opts) do
    # The library default rejects any request carrying an `origin` header
    # (every browser client) with 403. JWT auth in init/3 is the only gate.
    :accept
  end

  @impl true
  def handle_stream(stream_id, type, data, %{stream_type: stream_type} = state)
      when stream_type in ["video", "audio"] do
    stream = Map.get(state.streams, stream_id, new_stream(type))

    {parsed_data, buffer, leftover_bytes} =
      PackageHandler.expand_with(
        data,
        <<state.participant_id::size(4)-unit(8)>>,
        stream.package_handler[:buffer],
        stream.package_handler[:leftover_bytes]
      )

    stream = %{
      stream
      | package_handler: %{buffer: buffer, leftover_bytes: leftover_bytes}
    }

    state = put_in(state, [:streams, stream_id], stream)

    if byte_size(parsed_data) > 0 do
      :ok =
        PubSub.publish(
          state.room_id,
          {:room_stream, self(), parsed_data}
        )
    end

    {:ok, state}
  end

  # "event" sessions keep the no-op data path; the stream is still tracked
  # so room broadcasts are relayed to the client on it.
  def handle_stream(stream_id, type, _data, state) do
    {:ok, track_stream(state, stream_id, type)}
  end

  @impl true
  def handle_info({:room_stream, from, data}, state) do
    if from == self() do
      {:ok, state}
    else
      actions = for {stream_id, _stream} <- state.streams, do: {:send, stream_id, data}

      {:ok, state, actions}
    end
  end

  def handle_info(_msg, state) do
    {:ok, state}
  end

  @impl true
  def handle_datagram(data, state) do
    {:ok, state, [{:send_datagram, data}]}
  end

  @impl true
  def handle_stream_closed(stream_id, _reason, state) do
    {:ok, update_in(state.streams, &Map.delete(&1, stream_id))}
  end

  @impl true
  def handle_action_failed(action, reason, state) do
    Logger.error("action #{inspect(action)} failed: #{inspect(reason)}")

    {:ok, state}
  end

  @impl true
  def terminate(:normal, state) do
    Logger.info("state: #{inspect(state)} reason: :normal")

    :ok
  end

  # Every non-normal end — peer WT_CLOSE_SESSION, connection loss (both
  # arrive as `{closed, code, msg}`), session errors, handler stops — counts
  # as the participant leaving, matching the old "connection closed"
  # error-path trigger.
  def terminate(reason, %{stream_type: "event"} = state) do
    Logger.error("state: #{inspect(state)} reason: #{inspect(reason)}")

    {:ok, package} =
      PackageEncoder.encode(:event, %{event_name: "participant_left"}, state.participant_id)

    :ok =
      PubSub.publish(
        state.room_id,
        {:room_stream, self(), package}
      )

    :ok
  end

  def terminate(reason, state) do
    Logger.info("state: #{inspect(state)} reason: #{inspect(reason)}")

    :ok
  end

  defp track_stream(state, stream_id, type) do
    update_in(state.streams, &Map.put_new(&1, stream_id, new_stream(type)))
  end

  defp new_stream(type), do: %{type: type, package_handler: %{buffer: <<>>, leftover_bytes: 0}}
end
