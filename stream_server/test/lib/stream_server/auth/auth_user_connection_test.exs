defmodule StreamServer.AuthUserConnectionTest do
  use ExUnit.Case, async: false

  alias StreamServer.{AuthUserConnection, AuthToken, TestKeys}

  @stub __MODULE__.PortalStub

  setup do
    Application.put_env(:stream_server, :stream_admin_req_opts,
      plug: {Req.Test, @stub},
      retry: false
    )

    {private_pem, public_pem} = TestKeys.generate_pair()

    on_exit(fn -> Application.delete_env(:stream_server, :stream_admin_req_opts) end)

    {:ok,
     private_pem: private_pem,
     public_pem: public_pem,
     app_id: "app-#{System.unique_integer([:positive])}"}
  end

  defp claims(overrides \\ %{}) do
    Map.merge(
      %{
        room_id: "conference/audio/42",
        participant_id: 123,
        stream_type: "audio",
        custom_params: %{"id" => "id", "type" => "conference"}
      },
      overrides
    )
  end

  defp sign(context, claims, opts \\ []) do
    {:ok, auth_token} =
      AuthToken.generate_token(
        claims,
        context.private_pem,
        Keyword.merge([headers: %{"kid" => "#{context.app_id}/key-1"}], opts)
      )

    auth_token
  end

  defp stub_portal_key(public_pem, algorithm \\ "RS256") do
    Req.Test.stub(@stub, fn conn ->
      Req.Test.json(conn, %{"key" => public_pem, "algorithm" => algorithm})
    end)
  end

  test "connection request without required parameters" do
    assert {:error, "user cannot be authenticated. Auth token is not presented"} =
             AuthUserConnection.auth(nil)
  end

  test "valid kid token authenticates and namespaces the room id", context do
    stub_portal_key(context.public_pem)

    auth_token = sign(context, claims())

    assert {:ok,
            %{
              room_id: room_id,
              participant_id: 123,
              stream_type: "audio",
              custom_params: %{"id" => "id", "type" => "conference"}
            }} = AuthUserConnection.auth(auth_token)

    assert room_id == context.app_id <> "/conference/audio/42"
  end

  test "token without kid is rejected without contacting the portal", context do
    Req.Test.stub(@stub, fn conn ->
      send(self(), :portal_called)
      Req.Test.json(conn, %{"key" => context.public_pem, "algorithm" => "RS256"})
    end)

    {:ok, auth_token} = AuthToken.generate_token(claims(), context.private_pem)

    assert {:error, "kid is missing or malformed"} = AuthUserConnection.auth(auth_token)
    refute_received :portal_called
  end

  test "kid that does not split into two parts is rejected without contacting the portal",
       context do
    Req.Test.stub(@stub, fn conn ->
      send(self(), :portal_called)
      Req.Test.json(conn, %{"key" => context.public_pem, "algorithm" => "RS256"})
    end)

    {:ok, auth_token} =
      AuthToken.generate_token(claims(), context.private_pem, headers: %{"kid" => "no-separator"})

    assert {:error, "kid is missing or malformed"} = AuthUserConnection.auth(auth_token)
    refute_received :portal_called
  end

  test "portal error rejects the connection", context do
    Req.Test.stub(@stub, &Plug.Conn.send_resp(&1, 500, "internal server error"))

    auth_token = sign(context, claims())

    assert {:error, "public key cannot be fetched"} = AuthUserConnection.auth(auth_token)
  end

  test "token signed by another key is rejected", context do
    stub_portal_key(context.public_pem)

    {other_private_pem, _other_public_pem} = TestKeys.generate_pair()

    {:ok, auth_token} =
      AuthToken.generate_token(claims(), other_private_pem,
        headers: %{"kid" => "#{context.app_id}/key-1"}
      )

    assert {:error, "user cannot be authenticated"} = AuthUserConnection.auth(auth_token)
  end

  test "second token with the same kid is served from the cache", context do
    Req.Test.expect(@stub, fn conn ->
      Req.Test.json(conn, %{"key" => context.public_pem, "algorithm" => "RS256"})
    end)

    auth_token = sign(context, claims())

    assert {:ok, _} = AuthUserConnection.auth(auth_token)
    assert {:ok, _} = AuthUserConnection.auth(auth_token)
  end

  test "ES256 token verifies against the portal-declared algorithm", context do
    {private_pem, public_pem} = TestKeys.generate_pair({:ec, "P-256"})
    stub_portal_key(public_pem, "ES256")

    {:ok, auth_token} =
      AuthToken.generate_token(claims(), private_pem,
        algorithm: "ES256",
        headers: %{"kid" => "#{context.app_id}/key-1"}
      )

    assert {:ok, %{room_id: room_id}} = AuthUserConnection.auth(auth_token)
    assert room_id == context.app_id <> "/conference/audio/42"
  end

  test "room_id is required parameter", context do
    stub_portal_key(context.public_pem)

    auth_token = sign(context, claims() |> Map.delete(:room_id))

    assert {:error, "room_id is reuired"} = AuthUserConnection.auth(auth_token)
  end

  test "participant_id is required parameter", context do
    stub_portal_key(context.public_pem)

    auth_token = sign(context, claims() |> Map.delete(:participant_id))

    assert {:error, "participant_id is reuired"} = AuthUserConnection.auth(auth_token)
  end

  test "participant_id is not integer", context do
    stub_portal_key(context.public_pem)

    auth_token = sign(context, claims(%{participant_id: "123"}))

    assert {:error, "participant_id is reuired"} = AuthUserConnection.auth(auth_token)
  end

  test "stream_type is required parameter", context do
    stub_portal_key(context.public_pem)

    auth_token = sign(context, claims() |> Map.delete(:stream_type))

    assert {:error, "stream_type is reuired"} = AuthUserConnection.auth(auth_token)
  end
end
