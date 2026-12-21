defmodule StreamServer.AuthUserConnectionTest do
  use ExUnit.Case, async: false

  alias StreamServer.{AuthUserConnection, AuthToken, TestKeys}
  alias StreamServer.Auth.PublicKeyCache

  @stub __MODULE__.PortalStub

  setup do
    :ets.delete_all_objects(PublicKeyCache)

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

  defp claims(context, overrides \\ %{}) do
    Map.merge(
      %{
        room_id: "conference/audio/42",
        application_id: context.app_id,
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
        Keyword.merge([headers: %{"kid" => "key-1"}], opts)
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

  test "valid kid token authenticates and returns the raw room id", context do
    stub_portal_key(context.public_pem)

    auth_token = sign(context, claims(context))

    assert {:ok,
            %{
              room_id: "conference/audio/42",
              application_id: application_id,
              participant_id: 123,
              stream_type: "audio",
              custom_params: %{"id" => "id", "type" => "conference"}
            }} = AuthUserConnection.auth(auth_token)

    assert application_id == context.app_id
  end

  test "token without kid is rejected without contacting the portal", context do
    Req.Test.stub(@stub, fn conn ->
      send(self(), :portal_called)
      Req.Test.json(conn, %{"key" => context.public_pem, "algorithm" => "RS256"})
    end)

    {:ok, auth_token} = AuthToken.generate_token(claims(context), context.private_pem)

    assert {:error, "kid is missing or malformed"} = AuthUserConnection.auth(auth_token)
    refute_received :portal_called
  end

  test "kid content is used verbatim as the public key id", context do
    Req.Test.stub(@stub, fn conn ->
      conn = Plug.Conn.fetch_query_params(conn)
      send(self(), {:portal_params, conn.query_params})
      Req.Test.json(conn, %{"key" => context.public_pem, "algorithm" => "RS256"})
    end)

    {:ok, auth_token} =
      AuthToken.generate_token(claims(context), context.private_pem,
        headers: %{"kid" => "app-7/key-1"}
      )

    assert {:ok, _} = AuthUserConnection.auth(auth_token)
    assert_received {:portal_params, %{"id" => "app-7/key-1"} = params}
    refute Map.has_key?(params, "application_id")
  end

  test "portal error rejects the connection", context do
    Req.Test.stub(@stub, &Plug.Conn.send_resp(&1, 500, "internal server error"))

    auth_token = sign(context, claims(context))

    assert {:error, "public key cannot be fetched"} = AuthUserConnection.auth(auth_token)
  end

  test "token signed by another key is rejected", context do
    stub_portal_key(context.public_pem)

    {other_private_pem, _other_public_pem} = TestKeys.generate_pair()

    {:ok, auth_token} =
      AuthToken.generate_token(claims(context), other_private_pem,
        headers: %{"kid" => "key-1"}
      )

    assert {:error, "user cannot be authenticated"} = AuthUserConnection.auth(auth_token)
  end

  test "second token with the same kid is served from the cache", context do
    Req.Test.expect(@stub, fn conn ->
      Req.Test.json(conn, %{"key" => context.public_pem, "algorithm" => "RS256"})
    end)

    auth_token = sign(context, claims(context))

    assert {:ok, _} = AuthUserConnection.auth(auth_token)
    assert {:ok, _} = AuthUserConnection.auth(auth_token)
  end

  test "ES256 token verifies against the portal-declared algorithm", context do
    {private_pem, public_pem} = TestKeys.generate_pair({:ec, "P-256"})
    stub_portal_key(public_pem, "ES256")

    {:ok, auth_token} =
      AuthToken.generate_token(claims(context), private_pem,
        algorithm: "ES256",
        headers: %{"kid" => "key-1"}
      )

    assert {:ok, %{room_id: "conference/audio/42", application_id: application_id}} =
             AuthUserConnection.auth(auth_token)

    assert application_id == context.app_id
  end

  test "room_id is required parameter", context do
    stub_portal_key(context.public_pem)

    auth_token = sign(context, claims(context) |> Map.delete(:room_id))

    assert {:error, "room_id is reuired"} = AuthUserConnection.auth(auth_token)
  end

  test "application_id is required parameter", context do
    stub_portal_key(context.public_pem)

    auth_token = sign(context, claims(context) |> Map.delete(:application_id))

    assert {:error, "application_id is reuired"} = AuthUserConnection.auth(auth_token)
  end

  test "participant_id is required parameter", context do
    stub_portal_key(context.public_pem)

    auth_token = sign(context, claims(context) |> Map.delete(:participant_id))

    assert {:error, "participant_id is reuired"} = AuthUserConnection.auth(auth_token)
  end

  test "participant_id is not integer", context do
    stub_portal_key(context.public_pem)

    auth_token = sign(context, claims(context, %{participant_id: "123"}))

    assert {:error, "participant_id is reuired"} = AuthUserConnection.auth(auth_token)
  end

  test "stream_type is required parameter", context do
    stub_portal_key(context.public_pem)

    auth_token = sign(context, claims(context) |> Map.delete(:stream_type))

    assert {:error, "stream_type is reuired"} = AuthUserConnection.auth(auth_token)
  end
end
