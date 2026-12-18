defmodule SignalingServer.Auth.PublicKeyCacheTest do
  use ExUnit.Case, async: false

  alias SignalingServer.Auth.PublicKeyCache

  test "lookup returns the key while the entry is fresh" do
    :ok = PublicKeyCache.put("app-a/key-1", "PEM", "RS256")

    assert {:ok, "PEM", "RS256"} = PublicKeyCache.lookup("app-a/key-1")
  end

  test "lookup misses for an unknown kid" do
    assert :error = PublicKeyCache.lookup("app-a/never-fetched")
  end

  test "expired entry is a miss and is deleted" do
    stale_at = System.monotonic_time(:millisecond) - 61_000
    :ets.insert(PublicKeyCache, {"app-a/expired", "PEM", "RS256", stale_at})

    assert :error = PublicKeyCache.lookup("app-a/expired")
    assert [] = :ets.lookup(PublicKeyCache, "app-a/expired")
  end

  test "misses are not cached" do
    assert :error = PublicKeyCache.lookup("app-a/missing")
    assert [] = :ets.lookup(PublicKeyCache, "app-a/missing")
  end
end
