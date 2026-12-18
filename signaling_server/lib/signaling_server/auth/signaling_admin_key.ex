defmodule SignalingServer.Auth.SignalingAdminKey do
  alias SignalingServer.SignalingAdminAPI

  @error "public key cannot be fetched"

  def fetch(key_id) do
    case SignalingAdminAPI.fetch_public_key(key_id) do
      {:ok, %{"key" => key, "algorithm" => algorithm}}
      when is_binary(key) and is_binary(algorithm) ->
        {:ok, key, algorithm}

      _ ->
        {:error, @error}
    end
  end
end
