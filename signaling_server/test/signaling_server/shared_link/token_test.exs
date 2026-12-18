defmodule SignalingServer.SharedLink.TokenTest do
  use ExUnit.Case, async: false

  alias SignalingServer.Auth.PublicKeyCache
  alias SignalingServer.SharedLink.Token
  alias SignalingServer.Test.SharedLinkTokenHelper, as: Tokens

  @stub __MODULE__.Stub
  @conference_id "app-1/abc"

  setup do
    Application.put_env(:signaling_server, :signaling_admin_req_opts,
      plug: {Req.Test, @stub},
      retry: false
    )

    :ets.delete_all_objects(PublicKeyCache)

    stub_public_key(Tokens.kid(), Tokens.public_key_pem(), "RS256")

    on_exit(fn -> Application.delete_env(:signaling_server, :signaling_admin_req_opts) end)

    :ok
  end

  defp stub_public_key(kid, key, algorithm) do
    Req.Test.stub(@stub, fn conn ->
      conn = Plug.Conn.fetch_query_params(conn)

      assert conn.query_params["public_key_id"] == kid

      assert Plug.Conn.get_req_header(conn, "x-api-key") == [
               Application.fetch_env!(:signaling_server, :signaling_admin_api_key)
             ]

      send(self(), {:public_key_fetched, kid})

      Req.Test.json(conn, %{"key" => key, "algorithm" => algorithm})
    end)
  end

  test "valid token verifies and returns claims" do
    token = Tokens.mint(Tokens.valid_claims(@conference_id, 1))

    assert {:ok, claims} = Token.verify(token, @conference_id)
    assert claims["participant_id"] == 1
    assert claims["shared_link_id"] == "abc"
    assert claims["application_id"] == "app-1"
  end

  test "token for a different conference is rejected" do
    token = Tokens.mint(Tokens.valid_claims("app-1/other-link"))

    assert {:error, :unauthorized} = Token.verify(token, @conference_id)
  end

  test "token whose postfix does not recompose from its claims is rejected" do
    claims = %{Tokens.valid_claims(@conference_id) | "topic_postfix" => "app-1/def"}

    assert {:error, :unauthorized} =
             Token.verify(Tokens.mint(claims), "app-1/def")
  end

  test "token with a different topic_prefix is rejected" do
    claims = %{Tokens.valid_claims(@conference_id) | "topic_prefix" => "other_topic"}

    assert {:error, :unauthorized} = Token.verify(Tokens.mint(claims), @conference_id)
  end

  test "token without topic_prefix is rejected" do
    claims = Map.delete(Tokens.valid_claims(@conference_id), "topic_prefix")

    assert {:error, :unauthorized} = Token.verify(Tokens.mint(claims), @conference_id)
  end

  test "expired token is rejected" do
    claims = %{Tokens.valid_claims(@conference_id) | "exp" => Joken.current_time() - 10}

    assert {:error, :unauthorized} = Token.verify(Tokens.mint(claims), @conference_id)
  end

  test "token without exp is rejected" do
    claims = Map.delete(Tokens.valid_claims(@conference_id), "exp")

    assert {:error, :unauthorized} = Token.verify(Tokens.mint(claims), @conference_id)
  end

  test "token without participant_id is rejected" do
    claims = Map.delete(Tokens.valid_claims(@conference_id), "participant_id")

    assert {:error, :unauthorized} = Token.verify(Tokens.mint(claims), @conference_id)
  end

  test "token with a non-integer participant_id is rejected" do
    claims = %{Tokens.valid_claims(@conference_id) | "participant_id" => "abc"}

    assert {:error, :unauthorized} = Token.verify(Tokens.mint(claims), @conference_id)
  end

  test "token for a different host is rejected" do
    claims = %{Tokens.valid_claims(@conference_id) | "host" => "other.example.com"}

    assert {:error, :unauthorized} = Token.verify(Tokens.mint(claims), @conference_id)
  end

  test "token without host is rejected" do
    claims = Map.delete(Tokens.valid_claims(@conference_id), "host")

    assert {:error, :unauthorized} = Token.verify(Tokens.mint(claims), @conference_id)
  end

  test "token without application_id or shared_link_id is rejected" do
    for field <- ~w(application_id shared_link_id) do
      claims = Map.delete(Tokens.valid_claims(@conference_id), field)

      assert {:error, :unauthorized} = Token.verify(Tokens.mint(claims), @conference_id)
    end
  end

  test "token signed by a different key is rejected" do
    token = Tokens.mint(Tokens.valid_claims(@conference_id), Tokens.other_signer())

    assert {:error, :unauthorized} = Token.verify(token, @conference_id)
  end

  test "malformed input is rejected" do
    assert {:error, :unauthorized} = Token.verify("not-a-jwt", @conference_id)
    assert {:error, :unauthorized} = Token.verify(nil, @conference_id)
  end

  test "token without a kid header is rejected without contacting the portal" do
    Req.Test.stub(@stub, fn conn ->
      send(self(), :portal_contacted)
      Req.Test.json(conn, %{"key" => Tokens.public_key_pem(), "algorithm" => "RS256"})
    end)

    legacy_claims = %{
      "exp" => Joken.current_time() + 3_600,
      "participant_id" => 1,
      "shared_link_id" => "abc",
      "topic_prefix" => "shared_link_conference:"
    }

    token = Tokens.mint(legacy_claims, Tokens.signer(nil))

    assert {:error, :unauthorized} = Token.verify(token, @conference_id)
    refute_received :portal_contacted
  end

  test "token with a non-binary kid is rejected" do
    token =
      Tokens.mint(Tokens.valid_claims(@conference_id), Tokens.signer(123))

    assert {:error, :unauthorized} = Token.verify(token, @conference_id)
  end

  test "kid is used verbatim as the public key id" do
    kid = "app-1/key-1"
    stub_public_key(kid, Tokens.public_key_pem(), "RS256")

    token = Tokens.mint(Tokens.valid_claims(@conference_id), Tokens.signer(kid))

    assert {:ok, _claims} = Token.verify(token, @conference_id)
    assert_received {:public_key_fetched, ^kid}
  end

  test "portal error rejects the token" do
    Req.Test.stub(@stub, &Plug.Conn.send_resp(&1, 403, "forbidden"))

    token = Tokens.mint(Tokens.valid_claims(@conference_id))

    assert {:error, :unauthorized} = Token.verify(token, @conference_id)
  end

  test "non-RS256 key verifies" do
    jwk = JOSE.JWK.generate_key({:ec, "P-256"})
    {_fields, public_pem} = JOSE.JWK.to_pem(JOSE.JWK.to_public(jwk))

    kid = "ec-key-1"
    stub_public_key(kid, public_pem, "ES256")

    signer = Joken.Signer.create("ES256", jwk, %{"kid" => kid})
    token = Tokens.mint(Tokens.valid_claims(@conference_id), signer)

    assert {:ok, _claims} = Token.verify(token, @conference_id)
  end

  test "a warm cache avoids a second portal request" do
    token = Tokens.mint(Tokens.valid_claims(@conference_id))

    assert {:ok, _claims} = Token.verify(token, @conference_id)
    assert {:ok, _claims} = Token.verify(token, @conference_id)

    assert_received {:public_key_fetched, "key-1"}
    refute_received {:public_key_fetched, "key-1"}
  end
end
