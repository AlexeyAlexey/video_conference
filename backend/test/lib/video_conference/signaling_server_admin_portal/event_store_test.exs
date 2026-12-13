defmodule VideoConference.SignalingServerAdminPortal.EventStoreTest do
  use VideoConference.DataCase, async: false

  alias Ecto.Multi

  alias VideoConference.EventStore.{Event, ListenerRunner, ListenerState, Stream}
  alias VideoConference.SignalingServerAdminPortal.EventStore
  alias VideoConference.SignalingServerAdminPortal.EventStore.ListenersSupervisor
  alias VideoConference.SignalingServerAdminPortal.Repo, as: PortalRepo

  defmodule SignalingEvent do
    @moduledoc false
    defstruct [:stream_id, :name]
  end

  defmodule ListenerHelper do
    @moduledoc false
    def notify(message) do
      if pid = Application.get_env(:video_conference, :signaling_test_listener_inbox) do
        send(pid, message)
      end

      :ok
    end
  end

  defmodule RecordingListener do
    @moduledoc false
    use VideoConference.EventStore.Listener,
      name: "signaling-recording-listener",
      description: "records delivered signaling events",
      events: [
        VideoConference.SignalingServerAdminPortal.EventStoreTest.SignalingEvent
      ],
      retries: 0

    @impl true
    def handle_event(event) do
      ListenerHelper.notify({:signaling_listener, event})
    end
  end

  defp event_fixture(attrs \\ %{}) do
    Enum.into(attrs, %{stream_id: Ecto.UUID.generate(), name: "event"})
    |> then(&struct!(SignalingEvent, &1))
  end

  defp event_type, do: inspect(SignalingEvent)

  describe "append/1" do
    test "persists events with increasing seq on a created stream" do
      stream_id = Ecto.UUID.generate()
      first = event_fixture(%{stream_id: stream_id})
      second = event_fixture(%{stream_id: stream_id})

      assert {:ok, _} = PortalRepo.transaction(EventStore.append([first, second]))

      assert [one, two] = PortalRepo.all(from(e in Event, order_by: [asc: e.seq]))
      assert one.seq < two.seq
      assert one.stream_id == stream_id
      assert one.version == 1
      assert two.version == 2
      assert one.event_type == event_type()
      assert %DateTime{} = one.added_at
      assert :erlang.binary_to_term(one.payload) == first

      stream = PortalRepo.get_by!(Stream, stream_id: stream_id)
      assert stream.version == 2
      assert %DateTime{} = stream.created_at
      assert stream.deleted_at == nil
    end

    test "assigns contiguous versions per stream across transactions" do
      stream_id = Ecto.UUID.generate()

      assert {:ok, _} =
               PortalRepo.transaction(EventStore.append([event_fixture(%{stream_id: stream_id})]))

      assert {:ok, _} =
               PortalRepo.transaction(EventStore.append([event_fixture(%{stream_id: stream_id})]))

      assert PortalRepo.get_by!(Stream, stream_id: stream_id).version == 2

      assert [%Event{version: 1}, %Event{version: 2}] =
               PortalRepo.all(from(e in Event, order_by: [asc: e.version]))
    end

    test "counts versions independently per stream" do
      first = event_fixture()
      second = event_fixture()

      assert {:ok, _} = PortalRepo.transaction(EventStore.append([first, second]))

      assert PortalRepo.get_by!(Stream, stream_id: first.stream_id).version == 1
      assert PortalRepo.get_by!(Stream, stream_id: second.stream_id).version == 1
    end

    test "counts all appended events on the seeded $all stream" do
      assert {:ok, _} =
               PortalRepo.transaction(EventStore.append([event_fixture(), event_fixture()]))

      all = PortalRepo.get!(Stream, 0)
      assert all.stream_id == "$all"
      assert all.version == 2

      assert PortalRepo.aggregate(Event, :count) == all.version
    end

    test "rejects an event without a stream_id" do
      for stream_id <- [nil, ""] do
        event = event_fixture(%{stream_id: stream_id})

        assert {:error, _op, %Ecto.Changeset{} = changeset, _} =
                 PortalRepo.transaction(EventStore.append([event]))

        assert %{stream_id: ["can't be blank"]} = errors_on(changeset)
      end

      assert PortalRepo.aggregate(Event, :count) == 0
      assert PortalRepo.get!(Stream, 0).version == 0
    end

    test "rejects the reserved $all stream id" do
      event = event_fixture(%{stream_id: "$all"})

      assert {:error, _op, %Ecto.Changeset{} = changeset, _} =
               PortalRepo.transaction(EventStore.append([event]))

      assert %{stream_id: ["is reserved"]} = errors_on(changeset)
      assert PortalRepo.aggregate(Event, :count) == 0
      assert PortalRepo.get!(Stream, 0).version == 0
    end
  end

  describe "append/2" do
    test "extends an existing multi and rolls back with it" do
      event = event_fixture()

      multi =
        Multi.new()
        |> Multi.put(:marker, "value")
        |> EventStore.append([event])
        |> Multi.error(:failure, :boom)

      assert {:error, :failure, :boom, _} = PortalRepo.transaction(multi)
      refute PortalRepo.exists?(from(e in Event, where: e.stream_id == ^event.stream_id))
      assert PortalRepo.get!(Stream, 0).version == 0
    end
  end

  describe "get_events/2" do
    test "filters by event type names and seq cursor with decoded payloads" do
      first = event_fixture(%{name: "first"})
      second = event_fixture(%{name: "second"})

      assert {:ok, _} = PortalRepo.transaction(EventStore.append([first, second]))

      PortalRepo.insert!(%Event{
        stream_id: Ecto.UUID.generate(),
        version: 1,
        event_type: "Other.Module",
        payload: :erlang.term_to_binary(event_fixture())
      })

      assert [one, two] = EventStore.get_events([event_type()], 0)
      assert one.seq < two.seq
      assert one.payload == first
      assert two.payload == second

      assert [%Event{payload: %SignalingEvent{name: "second"}}] =
               EventStore.get_events([event_type()], one.seq)

      assert [%Event{event_type: "Other.Module"}] =
               EventStore.get_events(["Other.Module"], 0)

      assert EventStore.get_events(["Missing.Module"], 0) == []
    end
  end

  describe "portal data isolation" do
    test "events are stored in the signaling database only" do
      stream_count = VideoConference.StreamServerAdminPortal.Repo.aggregate(Stream, :count)

      assert {:ok, _} = PortalRepo.transaction(EventStore.append([event_fixture()]))

      assert PortalRepo.aggregate(Event, :count) == 1

      assert VideoConference.StreamServerAdminPortal.Repo.aggregate(Stream, :count) ==
               stream_count
    end
  end

  describe "listener runner" do
    setup do
      Application.put_env(:video_conference, :signaling_test_listener_inbox, self())

      on_exit(fn ->
        for {_, pid, _, _} <- DynamicSupervisor.which_children(ListenersSupervisor) do
          try do
            GenServer.stop(pid)
          catch
            :exit, _ -> :ok
          end
        end

        Application.delete_env(:video_conference, :signaling_test_listener_inbox)
      end)

      :ok
    end

    test "a configured listener receives a signaling event and advances its cursor" do
      assert Process.whereis(ListenersSupervisor)

      {:ok, _pid} =
        DynamicSupervisor.start_child(
          ListenersSupervisor,
          {ListenerRunner, {EventStore, RecordingListener}}
        )

      event = event_fixture(%{name: "delivered"})
      assert {:ok, _} = PortalRepo.transaction(EventStore.append([event]))

      assert_receive {:signaling_listener, %SignalingEvent{name: "delivered"}}

      %Event{seq: seq} = PortalRepo.get_by!(Event, stream_id: event.stream_id)

      listener = PortalRepo.get_by!(ListenerState, name: "signaling-recording-listener")
      assert listener.description == "records delivered signaling events"
      assert listener.status == "ok"
      assert listener.last_seen_seq == seq
    end
  end
end
