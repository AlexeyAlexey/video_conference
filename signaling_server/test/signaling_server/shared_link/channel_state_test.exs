defmodule SignalingServer.SharedLink.ChannelStateTest do
  use ExUnit.Case, async: false

  alias SignalingServer.SharedLink.ChannelState

  setup do
    link_id = "link-#{System.unique_integer([:positive])}"
    :ok = Phoenix.PubSub.subscribe(SignalingServer.PubSub, "shared_link_conference:" <> link_id)

    %{link_id: link_id}
  end

  defp spawn_client, do: spawn(fn -> Process.sleep(:infinity) end)

  defp room_pid(link_id) do
    [{room, _}] = Registry.lookup(SignalingServer.SharedLink.Registry, link_id)
    room
  end

  test "a room starts lazily on first join and returns an empty roster", %{link_id: link_id} do
    assert [] == Registry.lookup(SignalingServer.SharedLink.Registry, link_id)
    assert {:ok, []} = ChannelState.join(link_id, 1, spawn_client())
    assert [_] = Registry.lookup(SignalingServer.SharedLink.Registry, link_id)
  end

  test "late joiners get the roster with current state", %{link_id: link_id} do
    assert {:ok, []} = ChannelState.join(link_id, 1, spawn_client())
    assert_receive {:shared_link_event, "participant_joined", %{participant_id: 1}}

    ChannelState.set_name(link_id, 1, "Alice")
    ChannelState.set_audio_muted(link_id, 1, true)

    assert {:ok, [entry]} = ChannelState.join(link_id, 2, spawn_client())

    assert entry == %{
             participant_id: 1,
             participant_name: "Alice",
             audio_muted: true,
             video_muted: false
           }
  end

  test "join seeds the roster state and keeps it on rejoin", %{link_id: link_id} do
    attrs = %{name: "Alice", audio_muted: true}
    assert {:ok, []} = ChannelState.join(link_id, 1, spawn_client(), attrs)

    assert {:ok, [entry]} = ChannelState.join(link_id, 2, spawn_client())
    assert %{participant_name: "Alice", audio_muted: true, video_muted: false} = entry

    ChannelState.set_name(link_id, 1, "Bob")

    assert {:ok, _roster} =
             ChannelState.join(link_id, 1, spawn_client(), %{name: "Carol", video_muted: true})

    assert {:ok, roster} = ChannelState.join(link_id, 3, spawn_client())

    assert %{participant_name: "Bob", audio_muted: true, video_muted: false} =
             Enum.find(roster, &(&1.participant_id == 1))
  end

  test "join broadcasts participant_joined to the topic", %{link_id: link_id} do
    {:ok, []} = ChannelState.join(link_id, 1, spawn_client(), %{name: "Alice"})

    assert_receive {:shared_link_event, "participant_joined",
                    %{
                      participant_id: 1,
                      participant_name: "Alice",
                      audio_muted: false,
                      video_muted: false
                    }}
  end

  test "name and mute updates update the roster and broadcast", %{link_id: link_id} do
    {:ok, []} = ChannelState.join(link_id, 1, spawn_client())

    ChannelState.set_name(link_id, 1, "Bob")

    assert_receive {:shared_link_event, "participant_name_updated",
                    %{participant_id: 1, name: "Bob"}}

    ChannelState.set_audio_muted(link_id, 1, true)
    assert_receive {:shared_link_event, "audio_muted", %{participant_id: 1}}

    ChannelState.set_audio_muted(link_id, 1, false)
    assert_receive {:shared_link_event, "audio_unmuted", %{participant_id: 1}}

    ChannelState.set_video_muted(link_id, 1, true)
    assert_receive {:shared_link_event, "video_muted", %{participant_id: 1}}

    ChannelState.set_video_muted(link_id, 1, false)
    assert_receive {:shared_link_event, "video_unmuted", %{participant_id: 1}}

    {:ok, [entry]} = ChannelState.join(link_id, 2, spawn_client())
    assert %{participant_name: "Bob", audio_muted: false, video_muted: false} = entry
  end

  test "a name over 150 characters is rejected and not broadcast", %{link_id: link_id} do
    {:ok, []} = ChannelState.join(link_id, 1, spawn_client())

    long_name = String.duplicate("a", 151)
    assert {:error, :invalid_name} = ChannelState.set_name(link_id, 1, long_name)
    refute_receive {:shared_link_event, "participant_name_updated", _}, 100

    {:ok, [entry]} = ChannelState.join(link_id, 2, spawn_client())
    assert %{participant_name: nil} = entry
  end

  test "participant_left is broadcast when a connection dies", %{link_id: link_id} do
    client = spawn_client()
    {:ok, []} = ChannelState.join(link_id, 1, client)

    Process.exit(client, :kill)

    assert_receive {:shared_link_event, "participant_left", %{participant_id: 1}}
  end

  test "participant_left fires only when the last connection for an id ends", %{
    link_id: link_id
  } do
    client1 = spawn_client()
    client2 = spawn_client()

    {:ok, []} = ChannelState.join(link_id, 1, client1)
    assert_receive {:shared_link_event, "participant_joined", %{participant_id: 1}}

    {:ok, _} = ChannelState.join(link_id, 1, client2)
    refute_received {:shared_link_event, "participant_joined", _}

    Process.exit(client1, :kill)
    refute_receive {:shared_link_event, "participant_left", _}, 100

    Process.exit(client2, :kill)
    assert_receive {:shared_link_event, "participant_left", %{participant_id: 1}}
  end

  test "the room terminates when the last participant leaves", %{link_id: link_id} do
    client = spawn_client()
    {:ok, []} = ChannelState.join(link_id, 1, client)

    room = room_pid(link_id)
    ref = Process.monitor(room)

    Process.exit(client, :kill)

    assert_receive {:shared_link_event, "participant_left", %{participant_id: 1}}
    assert_receive {:DOWN, ^ref, :process, ^room, _reason}
  end
end
