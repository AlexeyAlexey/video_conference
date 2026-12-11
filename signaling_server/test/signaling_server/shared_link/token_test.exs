defmodule SignalingServer.SharedLink.TokenTest do
  use ExUnit.Case, async: false

  alias SignalingServer.SharedLink.Token
  alias SignalingServer.Test.SharedLinkTokenHelper, as: Tokens

  @link_id "link-abc"

  setup do
    Application.put_env(:signaling_server, :jwt_public_key, Tokens.public_key_pem())

    on_exit(fn ->
      Application.put_env(:signaling_server, :jwt_public_key, Tokens.public_key_pem())
    end)
  end

  test "valid token verifies and returns claims" do
    token = Tokens.mint(Tokens.valid_claims(@link_id, 1))

    assert {:ok, claims} = Token.verify(token, @link_id)
    assert claims["participant_id"] == 1
    assert claims["shared_link_id"] == @link_id
  end

  test "token for a different shared link is rejected" do
    token = Tokens.mint(Tokens.valid_claims("other-link"))

    assert {:error, :unauthorized} = Token.verify(token, @link_id)
  end

  test "token with a different topic_prefix is rejected" do
    claims = %{Tokens.valid_claims(@link_id) | "topic_prefix" => "other_topic:"}

    assert {:error, :unauthorized} = Token.verify(Tokens.mint(claims), @link_id)
  end

  test "token without topic_prefix is rejected" do
    claims = Map.delete(Tokens.valid_claims(@link_id), "topic_prefix")

    assert {:error, :unauthorized} = Token.verify(Tokens.mint(claims), @link_id)
  end

  test "expired token is rejected" do
    claims = %{Tokens.valid_claims(@link_id) | "exp" => Joken.current_time() - 10}

    assert {:error, :unauthorized} = Token.verify(Tokens.mint(claims), @link_id)
  end

  test "token without exp is rejected" do
    claims = Map.delete(Tokens.valid_claims(@link_id), "exp")

    assert {:error, :unauthorized} = Token.verify(Tokens.mint(claims), @link_id)
  end

  test "token without participant_id is rejected" do
    claims = Map.delete(Tokens.valid_claims(@link_id), "participant_id")

    assert {:error, :unauthorized} = Token.verify(Tokens.mint(claims), @link_id)
  end

  test "token with a non-integer participant_id is rejected" do
    claims = %{Tokens.valid_claims(@link_id) | "participant_id" => "abc"}

    assert {:error, :unauthorized} = Token.verify(Tokens.mint(claims), @link_id)
  end

  test "token signed by a different key is rejected" do
    token = Tokens.mint(Tokens.valid_claims(@link_id), Tokens.other_signer())

    assert {:error, :unauthorized} = Token.verify(token, @link_id)
  end

  test "malformed input is rejected" do
    assert {:error, :unauthorized} = Token.verify("not-a-jwt", @link_id)
    assert {:error, :unauthorized} = Token.verify(nil, @link_id)
  end

  test "without a configured key every token is rejected" do
    Application.delete_env(:signaling_server, :jwt_public_key)
    token = Tokens.mint(Tokens.valid_claims(@link_id))

    assert {:error, :unauthorized} = Token.verify(token, @link_id)
  end
end
