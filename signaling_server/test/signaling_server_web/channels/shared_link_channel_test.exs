defmodule SignalingServerWeb.SharedLinkChannelTest do
  use SignalingServerWeb.ChannelCase

  alias SignalingServer.Auth.PublicKeyCache
  alias SignalingServer.Test.SharedLinkTokenHelper, as: Tokens
  alias SignalingServerWeb.{SharedLinkChannel, UserSocket}

  @stub __MODULE__.Stub
  @conference_id "app-1/abc"
  @topic "shared_link_conference:app-1/abc"

  setup do
    Application.put_env(:signaling_server, :signaling_admin_req_opts,
      plug: {Req.Test, @stub},
      retry: false
    )

    :ets.delete_all_objects(PublicKeyCache)

    Req.Test.stub(@stub, fn conn ->
      conn = Plug.Conn.fetch_query_params(conn)
      Req.Test.json(conn, %{"key" => Tokens.public_key_pem(), "algorithm" => "RS256"})
    end)

    on_exit(fn -> Application.delete_env(:signaling_server, :signaling_admin_req_opts) end)

    :ok
  end

  defp socket_for(participant_id) do
    socket(UserSocket, "socket-#{participant_id}-#{System.unique_integer([:positive])}", %{})
  end

  defp join_channel(
         participant_id,
         conference_id \\ @conference_id,
         claims_fun \\ & &1,
         extra_params \\ %{}
       ) do
    token = Tokens.mint(claims_fun.(Tokens.valid_claims(conference_id, participant_id)))

    subscribe_and_join(
      socket_for(participant_id),
      SharedLinkChannel,
      "shared_link_conference:#{conference_id}",
      Map.put(extra_params, "token", token)
    )
  end

  describe "join/3 authorization" do
    test "valid token joins with an empty roster" do
      assert {:ok, %{participants: []}, _socket} = join_channel(1)
    end

    test "missing token is rejected" do
      assert {:error, %{reason: "unauthorized"}} =
               subscribe_and_join(socket_for(1), SharedLinkChannel, @topic, %{})
    end

    test "malformed token is rejected" do
      assert {:error, %{reason: "unauthorized"}} =
               subscribe_and_join(socket_for(1), SharedLinkChannel, @topic, %{
                 "token" => "not-a-jwt"
               })
    end

    test "token without a kid is rejected" do
      token = Tokens.mint(Tokens.valid_claims(@conference_id, 1), Tokens.signer(nil))

      assert {:error, %{reason: "unauthorized"}} =
               subscribe_and_join(socket_for(1), SharedLinkChannel, @topic, %{
                 "token" => token
               })
    end

    test "token for a different conference is rejected" do
      token = Tokens.mint(Tokens.valid_claims("app-1/other-link", 1))

      assert {:error, %{reason: "unauthorized"}} =
               subscribe_and_join(socket_for(1), SharedLinkChannel, @topic, %{
                 "token" => token
               })
    end

    test "token for the same link under a different application is rejected" do
      token = Tokens.mint(Tokens.valid_claims("app-2/abc", 1))

      assert {:error, %{reason: "unauthorized"}} =
               subscribe_and_join(socket_for(1), SharedLinkChannel, @topic, %{
                 "token" => token
               })
    end

    test "token with a different topic_prefix is rejected" do
      assert {:error, %{reason: "unauthorized"}} =
               join_channel(1, @conference_id, &%{&1 | "topic_prefix" => "other_topic"})
    end

    test "token for a different host is rejected" do
      assert {:error, %{reason: "unauthorized"}} =
               join_channel(1, @conference_id, &%{&1 | "host" => "other.example.com"})
    end

    test "expired token is rejected" do
      assert {:error, %{reason: "unauthorized"}} =
               join_channel(1, @conference_id, &%{&1 | "exp" => Joken.current_time() - 10})
    end

    test "token without exp is rejected" do
      assert {:error, %{reason: "unauthorized"}} =
               join_channel(1, @conference_id, &Map.delete(&1, "exp"))
    end

    test "token without participant_id is rejected" do
      assert {:error, %{reason: "unauthorized"}} =
               join_channel(1, @conference_id, &Map.delete(&1, "participant_id"))
    end

    test "optional join param of the wrong type is rejected" do
      assert {:error, %{reason: "unauthorized"}} =
               join_channel(1, @conference_id, & &1, %{"audio_muted" => "yes"})
    end

    test "participant_name join param over 150 characters is rejected" do
      params = %{"participant_name" => String.duplicate("a", 151)}

      assert {:error, %{reason: "unauthorized"}} =
               join_channel(1, @conference_id, & &1, params)
    end

    test "token signed by a different key is rejected" do
      token = Tokens.mint(Tokens.valid_claims(@conference_id, 1), Tokens.other_signer())

      assert {:error, %{reason: "unauthorized"}} =
               subscribe_and_join(socket_for(1), SharedLinkChannel, @topic, %{
                 "token" => token
               })
    end
  end

  describe "roster and presence" do
    test "join reply lists already-connected participants, not the joiner" do
      {:ok, %{participants: []}, socket1} = join_channel(1)

      :ok = Phoenix.PubSub.subscribe(SignalingServer.PubSub, @topic)
      push(socket1, "participant_name_updated", %{"name" => "Alice"})
      assert_receive {:shared_link_event, "participant_name_updated", %{participant_id: 1}}

      {:ok, %{participants: roster}, _socket2} = join_channel(2)

      assert roster == [
               %{
                 participant_id: 1,
                 participant_name: "Alice",
                 audio_muted: false,
                 video_muted: false
               }
             ]
    end

    test "same link id under different applications lands in isolated conferences" do
      {:ok, %{participants: []}, _socket1} = join_channel(1, "app-1/abc")
      {:ok, %{participants: []}, _socket2} = join_channel(2, "app-2/abc")

      {:ok, %{participants: roster}, _socket3} = join_channel(3, "app-2/abc")

      refute Enum.any?(roster, &(&1.participant_id == 1))
    end

    test "optional join params seed the roster entry" do
      params = %{
        "participant_name" => "Alice",
        "audio_muted" => true,
        "video_muted" => true
      }

      {:ok, _, _observer} = join_channel(2)
      {:ok, _, _socket1} = join_channel(1, @conference_id, & &1, params)

      assert_push "participant_joined", %{
        participant_id: 1,
        participant_name: "Alice",
        audio_muted: true,
        video_muted: true
      }

      {:ok, %{participants: roster}, _socket3} = join_channel(3)

      assert %{
               participant_id: 1,
               participant_name: "Alice",
               audio_muted: true,
               video_muted: true
             } = Enum.find(roster, &(&1.participant_id == 1))
    end

    test "others are notified on join" do
      {:ok, _, _socket1} = join_channel(1)
      {:ok, _, _socket2} = join_channel(2)

      assert_push "participant_joined", %{
        participant_id: 2,
        participant_name: nil,
        audio_muted: false,
        video_muted: false
      }

      refute_push "participant_joined", _
    end

    test "others are notified on disconnect" do
      {:ok, _, socket1} = join_channel(1)
      {:ok, _, _socket2} = join_channel(2)
      assert_push "participant_joined", %{participant_id: 2}

      Process.unlink(socket1.channel_pid)
      leave(socket1)

      assert_push "participant_left", %{participant_id: 1}
    end
  end

  describe "participant state events" do
    test "participant_name_updated is rebroadcast with the sender's participant_id" do
      {:ok, _, socket1} = join_channel(1)
      {:ok, _, _socket2} = join_channel(2)
      assert_push "participant_joined", %{participant_id: 2}

      push(socket1, "participant_name_updated", %{"name" => "Alice"})

      assert_push "participant_name_updated", %{participant_id: 1, name: "Alice"}
      refute_push "participant_name_updated", _
    end

    test "participant_name_updated over 150 characters is rejected" do
      {:ok, _, socket1} = join_channel(1)
      {:ok, _, _socket2} = join_channel(2)
      assert_push "participant_joined", %{participant_id: 2}

      ref = push(socket1, "participant_name_updated", %{"name" => String.duplicate("a", 151)})

      assert_reply ref, :error, %{reason: :invalid_name}
      refute_push "participant_name_updated", _
    end

    test "mute events are rebroadcast with the sender's participant_id" do
      {:ok, _, socket1} = join_channel(1)
      {:ok, _, _socket2} = join_channel(2)
      assert_push "participant_joined", %{participant_id: 2}

      for event <- ~w(audio_muted audio_unmuted video_muted video_unmuted) do
        push(socket1, event, %{})
        assert_push ^event, %{participant_id: 1}
        refute_push ^event, _
      end
    end
  end
end
