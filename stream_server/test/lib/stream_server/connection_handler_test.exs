defmodule StreamServer.ConnectionHandlerTest do
  use ExUnit.Case, async: false

  import StreamServer.ConnectionSessionMock

  alias StreamServer.ConnectionHandler
  alias StreamServer.AuthToken
  alias StreamServer.TestKeys
  alias StreamServer.Auth.PublicKeyCache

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
      AuthToken.generate_token(claims, context.private_pem,
        headers: %{"kid" => "key-1"}
      )

    auth_token
  end

  describe "phone call" do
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

      assert {:continue, state} =
               mock_connection_session(path: "/", auth_token: auth_token)
               |> ConnectionHandler.handle_session()

      assert state ==
               data
               |> Map.take([:room_id, :application_id, :participant_id, :custom_params, :stream_type])
               |> Map.update!(:room_id, &(context.app_id <> "/" <> &1))
    end

    test "auth token is required" do
      assert {:error, %{error: "auth token is required"}} =
               mock_connection_session(path: "/", auth_token: "")
               |> ConnectionHandler.handle_session()
    end
  end

  describe "conference" do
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

      assert {:continue, state} =
               mock_connection_session(path: "/", auth_token: auth_token)
               |> ConnectionHandler.handle_session()

      assert state ==
               data
               |> Map.take([:room_id, :application_id, :participant_id, :custom_params, :stream_type])
               |> Map.update!(:room_id, &(context.app_id <> "/" <> &1))
    end

    test "auth token is required" do
      assert {:error, %{error: "auth token is required"}} =
               mock_connection_session(path: "/", auth_token: "")
               |> ConnectionHandler.handle_session()
    end
  end
end
