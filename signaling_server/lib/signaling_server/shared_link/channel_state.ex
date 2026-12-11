defmodule SignalingServer.SharedLink.ChannelState do
  @moduledoc """
  Owns the participant roster of one shared-link conference.

  One process per `shared_link_id`, registered in
  `SignalingServer.SharedLink.Registry` and started lazily under
  `SignalingServer.SharedLink.ChannelStateSupervisor` on first join.

  Each join monitors the channel pid and refcounts connections per
  `participant_id` (one token can be reused across tabs). `:DOWN` drops the
  ref; when the last connection for a `participant_id` ends it is removed and
  `participant_left` is broadcast to the conference topic. When the roster
  empties the room terminates, releasing its state.
  """

  use GenServer

  alias SignalingServer.SharedLink.Participant

  @registry SignalingServer.SharedLink.Registry
  @supervisor SignalingServer.SharedLink.ChannelStateSupervisor
  @pubsub SignalingServer.PubSub

  ## Client API

  def start_link(shared_link_id) do
    GenServer.start_link(__MODULE__, shared_link_id, name: via(shared_link_id))
  end

  @doc """
  Registers `participant_id`'s connection (`channel_pid`) in the conference.

  `attrs` — a map of `Participant` fields, typically from
  `Participant.from_claims/1` — seeds the roster entry on a participant's
  first connection; later connections keep the entry's current state.

  Returns `{:ok, roster}` — the other participants currently connected, each
  serialized via `Participant.to_map/1`.
  """
  def join(shared_link_id, participant_id, channel_pid \\ self(), attrs \\ %{}) do
    with {:ok, room} <- ensure_room(shared_link_id) do
      GenServer.call(room, {:join, participant_id, channel_pid, attrs})
    end
  end

  def set_name(shared_link_id, participant_id, name),
    do: call_room(shared_link_id, {:set_name, participant_id, name})

  def set_audio_muted(shared_link_id, participant_id, muted?),
    do: call_room(shared_link_id, {:set_audio_muted, participant_id, muted?})

  def set_video_muted(shared_link_id, participant_id, muted?),
    do: call_room(shared_link_id, {:set_video_muted, participant_id, muted?})

  defp call_room(shared_link_id, message) do
    case Registry.lookup(@registry, shared_link_id) do
      [{room, _}] -> GenServer.call(room, message)
      [] -> :ok
    end
  end

  defp ensure_room(shared_link_id) do
    case DynamicSupervisor.start_child(@supervisor, {__MODULE__, shared_link_id}) do
      {:ok, room} -> {:ok, room}
      {:error, {:already_started, room}} -> {:ok, room}
    end
  end

  defp via(shared_link_id), do: {:via, Registry, {@registry, shared_link_id}}

  ## Server callbacks

  @impl true
  def init(shared_link_id) do
    {:ok, %{shared_link_id: shared_link_id, participants: %{}}}
  end

  @impl true
  def handle_call({:join, participant_id, channel_pid, attrs}, _from, state) do
    ref = Process.monitor(channel_pid)

    entry =
      Map.get(state.participants, participant_id, %{
        participant: struct(%Participant{id: participant_id}, attrs),
        refs: MapSet.new()
      })

    first_connection? = MapSet.size(entry.refs) == 0

    state =
      put_in(state.participants[participant_id], %{entry | refs: MapSet.put(entry.refs, ref)})

    if first_connection? do
      broadcast(state, "participant_joined", Participant.to_map(entry.participant))
    end

    roster =
      state.participants
      |> Map.delete(participant_id)
      |> Enum.map(fn {_id, %{participant: participant}} -> Participant.to_map(participant) end)

    {:reply, {:ok, roster}, state}
  end

  def handle_call({:set_name, participant_id, name}, _from, state) do
    if Participant.name_valid?(name) do
      state = update_participant(state, participant_id, &%{&1 | name: name})
      broadcast(state, "participant_name_updated", %{participant_id: participant_id, name: name})
      {:reply, :ok, state}
    else
      {:reply, {:error, :invalid_name}, state}
    end
  end

  def handle_call({:set_audio_muted, participant_id, muted?}, _from, state) do
    state = update_participant(state, participant_id, &%{&1 | audio_muted: muted?})
    broadcast(state, mute_event("audio", muted?), %{participant_id: participant_id})
    {:reply, :ok, state}
  end

  def handle_call({:set_video_muted, participant_id, muted?}, _from, state) do
    state = update_participant(state, participant_id, &%{&1 | video_muted: muted?})
    broadcast(state, mute_event("video", muted?), %{participant_id: participant_id})
    {:reply, :ok, state}
  end

  @impl true
  def handle_info({:DOWN, ref, :process, _pid, _reason}, state) do
    {left?, participant_id, participants} = drop_ref(state.participants, ref)
    state = %{state | participants: participants}

    if left? do
      broadcast(state, "participant_left", %{participant_id: participant_id})
    end

    if map_size(participants) == 0 do
      {:stop, :normal, state}
    else
      {:noreply, state}
    end
  end

  defp drop_ref(participants, ref) do
    Enum.find_value(participants, {false, nil, participants}, fn {participant_id, entry} ->
      if MapSet.member?(entry.refs, ref) do
        refs = MapSet.delete(entry.refs, ref)

        if MapSet.size(refs) == 0 do
          {true, participant_id, Map.delete(participants, participant_id)}
        else
          {false, participant_id, put_in(participants[participant_id].refs, refs)}
        end
      end
    end)
  end

  defp update_participant(state, participant_id, fun) do
    case Map.fetch(state.participants, participant_id) do
      {:ok, entry} ->
        put_in(state.participants[participant_id].participant, fun.(entry.participant))

      :error ->
        state
    end
  end

  defp mute_event(kind, true), do: "#{kind}_muted"
  defp mute_event(kind, false), do: "#{kind}_unmuted"

  defp broadcast(state, event, payload) do
    Phoenix.PubSub.broadcast(
      @pubsub,
      topic(state.shared_link_id),
      {:shared_link_event, event, payload}
    )
  end

  defp topic(shared_link_id), do: "shared_link_conference:" <> shared_link_id
end
