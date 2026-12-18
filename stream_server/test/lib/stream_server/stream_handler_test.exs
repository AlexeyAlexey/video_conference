defmodule StreamServer.StreamHandlerTest do
  use ExUnit.Case, async: true

  import StreamServer.StreamMock
  alias StreamServer.StreamHandler

  describe "phone call" do
    test "successfully" do
      state = %{
        room_id: "app-1/phone_call:123e4567-e89b-12d3-a456-426614174000",
        application_id: "app-1",
        participant_id: 123,
        custom_params: %{
          "id" => "id",
          "from" => "local@123",
          "to" => "host1@1234",
          "direction" => "outcome",
          "stream_type" => "audio",
          "type" => "phone_call"
        },
        health_check: %{call_counter: 0, speed: 0, start_time: ~U[2026-10-20 14:15:52.616604Z]}
      }

      assert {:continue, updated_state} = mock_stream() |> StreamHandler.handle_stream(state)

      assert updated_state
             |> Map.take([
               :room_id,
               :application_id,
               :participant_id,
               :custom_params,
               :package_handler
             ]) ==
               state
               |> Map.take([:room_id, :application_id, :participant_id, :custom_params])
               |> Map.put(:package_handler, %{buffer: <<>>, leftover_bytes: 0})
    end

    test "subscribed to call topic" do
      state = %{
        room_id: room_id = "phone_call:123e4567-e89b-12d3-a456-426614174000",
        participant_id: 123,
        custom_params: %{
          "id" => "id",
          "from" => "local@123",
          "to" => "host1@1234",
          "direction" => "outcome",
          "stream_type" => "audio",
          "type" => "phone_call"
        }
      }

      topic = room_id

      assert PubSub.subscribers(topic) == []

      assert mock_stream() |> StreamHandler.handle_stream(state)

      pid = self()

      assert PubSub.subscribers(topic) == [pid]
    end
  end

  describe "conference" do
    test "successfully" do
      state = %{
        room_id: "conference:123e4567-e89b-12d3-a456-426614174000",
        participant_id: 123,
        custom_params: %{
          "id" => "id",
          "conference_id" => "XXXXXXXXXX",
          "stream_type" => "audio",
          "type" => "phone_call"
        },
        health_check: %{call_counter: 0, speed: 0, start_time: ~U[2026-10-20 14:15:52.616604Z]}
      }

      assert {:continue, updated_state} = mock_stream() |> StreamHandler.handle_stream(state)

      assert updated_state
             |> Map.take([
               :room_id,
               :participant_id,
               :custom_params,
               :package_handler
             ]) ==
               state
               |> Map.take([
                 :room_id,
                 :participant_id,
                 :custom_params
               ])
               |> Map.put(:package_handler, %{buffer: <<>>, leftover_bytes: 0})
    end

    test "subscribed to conference topic" do
      state = %{
        room_id: room_id = "conference:123e4567-e89b-12d3-a456-426614174000",
        participant_id: 123,
        custom_params: %{
          "id" => "id",
          "conference_id" => "XXXXXXXXXX",
          "stream_type" => "audio",
          "type" => "phone_call"
        }
      }

      topic = room_id

      assert PubSub.subscribers(topic) == []

      assert mock_stream() |> StreamHandler.handle_stream(state)

      pid = self()

      assert PubSub.subscribers(topic) == [pid]
    end
  end

  describe "conference handle data" do
    test "expand stream package with participant_id" do
      state = %{
        room_id: room_id = "conference:123e4567-e89b-12d3-a456-426614174000",
        participant_id: participant_id = 123,
        stream_type: "audio",
        custom_params: %{
          "id" => "id",
          "conference_id" => "XXXXXXXXXX",
          "stream_type" => "audio",
          "type" => "phone_call"
        },
        package_handler: %{buffer: <<>>, leftover_bytes: 0},
        health_check: %{
          call_counter: 0,
          speed: 0,
          start_time: ~U[2026-10-20 14:15:52.616604Z],
          logged_at: ~U[2026-10-20 14:15:52.616604Z]
        }
      }

      :ok = PubSub.subscribe(self(), room_id)

      data = <<77, 83, 21::size(4)-unit(8), 3::8, "waiting_time_expired", 77, 83>>

      assert {:continue, updated_state} = StreamHandler.handle_data(data, mock_stream(), state)

      updated_state =
        updated_state
        |> Map.take([
          :room_id,
          :participant_id,
          :custom_params,
          :stream_type
        ])

      assert updated_state ==
               state
               |> Map.take([
                 :room_id,
                 :participant_id,
                 :custom_params,
                 :stream_type
               ])

      assert_receive {:room_stream, _pid,
                      <<77, 83, 69, 25::size(4)-unit(8), ^participant_id::size(4)-unit(8), 3::8,
                        "waiting_time_expired">>}
    end
  end
end
