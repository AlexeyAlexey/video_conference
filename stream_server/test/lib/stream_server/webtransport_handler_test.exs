defmodule StreamServer.WebtransportHandlerTest do
  use ExUnit.Case, async: false

  import StreamServer.ConnectionSessionMock
  import StreamServer.StreamMock

  alias StreamServer.WebtransportHandler
  alias StreamServer.AuthToken
  alias StreamServer.TestKeys
  alias StreamServer.Auth.PublicKeyCache
  alias StreamServer.PackageStreamHandler.PackageEncoder

  @stub __MODULE__.PortalStub

  setup do
    :ets.delete_all_objects(PublicKeyCache)

    Application.put_env(:stream_server, :stream_admin_req_opts,
      plug: {Req.Test, @stub},
      retry: false
    )

    {private_pem, public_pem} = TestKeys.generate_pair()

    Req.Test.stub(@stub, fn conn ->
      Req.Test.json(conn, %{"key" => public_pem, "algorithm" => "RS256"})
    end)

    on_exit(fn -> Application.delete_env(:stream_server, :stream_admin_req_opts) end)

    {:ok, private_pem: private_pem, app_id: "app-#{System.unique_integer([:positive])}"}
  end

  defp sign(context, claims) do
    {:ok, auth_token} =
      AuthToken.generate_token(claims, context.private_pem, headers: %{"kid" => "key-1"})

    auth_token
  end

  defp handler_state(overrides \\ %{}) do
    Map.merge(
      %{
        session: self(),
        room_id: "app-1/room-#{System.unique_integer([:positive])}",
        application_id: "app-1",
        participant_id: 123,
        stream_type: "audio",
        custom_params: %{},
        streams: %{}
      },
      overrides
    )
  end

  describe "init/3 phone call" do
    test "successfully", context do
      data = %{
        room_id: "phone_call:123e4567-e89b-12d3-a456-426614174000",
        application_id: context.app_id,
        participant_id: 123,
        stream_type: "audio",
        custom_params: %{
          "id" => "id",
          "from" => "local@123",
          "to" => "host1@1234",
          "direction" => "outcome",
          "stream_type" => "audio",
          "type" => "phone_call"
        }
      }

      auth_token = sign(context, data)

      assert {:ok, state} =
               WebtransportHandler.init(
                 self(),
                 mock_connection_session(path: "/", auth_token: auth_token),
                 %{}
               )

      assert state ==
               data
               |> Map.take([
                 :room_id,
                 :application_id,
                 :participant_id,
                 :custom_params,
                 :stream_type
               ])
               |> Map.update!(:room_id, &(context.app_id <> "/" <> &1))
               |> Map.put(:session, self())
               |> Map.put(:streams, %{})
    end

    test "subscribes the session to the room topic", context do
      data = %{
        room_id: "phone_call:room-#{System.unique_integer([:positive])}",
        application_id: context.app_id,
        participant_id: 123,
        stream_type: "audio",
        custom_params: %{}
      }

      auth_token = sign(context, data)

      assert {:ok, state} =
               WebtransportHandler.init(
                 self(),
                 mock_connection_session(path: "/", auth_token: auth_token),
                 %{}
               )

      assert PubSub.subscribers(state.room_id) == [self()]

      PubSub.unsubscribe(self(), state.room_id)
    end

    test "auth token is required" do
      assert {:error, %{error: "auth token is required"}} =
               WebtransportHandler.init(
                 self(),
                 mock_connection_session(path: "/", auth_token: ""),
                 %{}
               )
    end
  end

  describe "init/3 conference" do
    test "successfully", context do
      data = %{
        room_id: "conference/audio/42",
        application_id: context.app_id,
        participant_id: 123,
        stream_type: "audio",
        custom_params: %{
          "id" => "id",
          "conference_id" => "XXXXXXXXXX",
          "stream_type" => "audio",
          "type" => "conference"
        }
      }

      auth_token = sign(context, data)

      assert {:ok, state} =
               WebtransportHandler.init(
                 self(),
                 mock_connection_session(path: "/", auth_token: auth_token),
                 %{}
               )

      assert state ==
               data
               |> Map.take([
                 :room_id,
                 :application_id,
                 :participant_id,
                 :custom_params,
                 :stream_type
               ])
               |> Map.update!(:room_id, &(context.app_id <> "/" <> &1))
               |> Map.put(:session, self())
               |> Map.put(:streams, %{})
    end

    test "auth token is required" do
      assert {:error, %{error: "auth token is required"}} =
               WebtransportHandler.init(
                 self(),
                 mock_connection_session(path: "/", auth_token: ""),
                 %{}
               )
    end
  end

  describe "origin_check/2" do
    test "accepts requests carrying an origin header" do
      assert :accept =
               WebtransportHandler.origin_check(
                 [{<<"origin">>, <<"https://example.com">>}],
                 %{}
               )
    end

    test "accepts requests without an origin header" do
      assert :accept = WebtransportHandler.origin_check([], %{})
    end
  end

  describe "handle_stream/4" do
    test "expands stream packages with participant_id and publishes to the room" do
      state = handler_state(%{participant_id: participant_id = 123})

      :ok = PubSub.subscribe(self(), state.room_id)

      data = <<77, 83, 21::size(4)-unit(8), 3::8, "waiting_time_expired", 77, 83>>

      assert {:ok, updated_state} =
               WebtransportHandler.handle_stream(mock_stream(), :bidi, data, state)

      assert %{0 => %{type: :bidi, package_handler: %{buffer: <<77, 83>>, leftover_bytes: 0}}} =
               updated_state.streams

      assert_receive {:room_stream, _pid,
                      <<77, 83, 69, 25::size(4)-unit(8), ^participant_id::size(4)-unit(8), 3::8,
                        "waiting_time_expired">>}
    end

    test "event session data is a no-op but the stream is tracked" do
      state = handler_state(%{stream_type: "event"})

      :ok = PubSub.subscribe(self(), state.room_id)

      assert {:ok, updated_state} =
               WebtransportHandler.handle_stream(mock_stream(), :bidi, <<1, 2, 3>>, state)

      assert %{0 => %{type: :bidi}} = updated_state.streams

      refute_received {:room_stream, _pid, _data}
    end
  end

  describe "handle_info/2" do
    test "relays room messages to all tracked streams" do
      state =
        handler_state(%{
          streams: %{
            0 => %{type: :bidi, package_handler: %{buffer: <<>>, leftover_bytes: 0}},
            4 => %{type: :uni, package_handler: %{buffer: <<>>, leftover_bytes: 0}}
          }
        })

      from = spawn(fn -> :ok end)

      assert {:ok, ^state, actions} =
               WebtransportHandler.handle_info({:room_stream, from, "data"}, state)

      assert Enum.sort(actions) == Enum.sort([{:send, 0, "data"}, {:send, 4, "data"}])
    end

    test "suppresses messages published by the session itself" do
      state =
        handler_state(%{
          streams: %{0 => %{type: :bidi, package_handler: %{buffer: <<>>, leftover_bytes: 0}}}
        })

      assert {:ok, ^state} =
               WebtransportHandler.handle_info({:room_stream, self(), "data"}, state)
    end
  end

  describe "handle_datagram/2" do
    test "echoes the datagram" do
      state = handler_state()

      assert {:ok, ^state, [{:send_datagram, "ping"}]} =
               WebtransportHandler.handle_datagram("ping", state)
    end
  end

  describe "handle_stream_closed/3" do
    test "drops the closed stream entry" do
      stream = %{type: :bidi, package_handler: %{buffer: <<>>, leftover_bytes: 0}}
      state = handler_state(%{streams: %{0 => stream, 4 => stream}})

      assert {:ok, updated_state} =
               WebtransportHandler.handle_stream_closed(0, :normal, state)

      assert %{4 => ^stream} = updated_state.streams
      refute Map.has_key?(updated_state.streams, 0)
    end
  end

  describe "terminate/2" do
    test "publishes participant_left on non-normal reasons for event sessions" do
      state = handler_state(%{stream_type: "event", participant_id: participant_id = 123})

      :ok = PubSub.subscribe(self(), state.room_id)

      {:ok, package} =
        PackageEncoder.encode(:event, %{event_name: "participant_left"}, participant_id)

      for reason <- [
            {:error, "connection closed"},
            {:closed, 0, "connection closed"},
            {:closed, 0, "user_ended_call"},
            {:shutdown, {:session_error, 1}},
            {:shutdown, {:connection_error, :timeout}},
            {:connection_error, :reset}
          ] do
        assert :ok = WebtransportHandler.terminate(reason, state)
        assert_receive {:room_stream, _pid, ^package}, 500
      end
    end

    test "does not publish participant_left on normal termination" do
      state = handler_state(%{stream_type: "event"})

      :ok = PubSub.subscribe(self(), state.room_id)

      assert :ok = WebtransportHandler.terminate(:normal, state)

      refute_received {:room_stream, _pid, _data}
    end

    test "does not publish participant_left for non-event sessions" do
      state = handler_state(%{stream_type: "audio"})

      :ok = PubSub.subscribe(self(), state.room_id)

      assert :ok = WebtransportHandler.terminate({:error, "connection closed"}, state)

      refute_received {:room_stream, _pid, _data}
    end
  end

  describe "handle_action_failed/3" do
    test "logs the failure and keeps the state" do
      state = handler_state()

      assert {:ok, ^state} =
               WebtransportHandler.handle_action_failed(
                 {:send, 0, "data"},
                 :send_buffer_full,
                 state
               )
    end
  end
end
