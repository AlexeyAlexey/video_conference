defmodule StreamServer.Auth.StreamAdminKey do
  alias StreamServer.StreamAdminAPI

  @error "public key cannot be fetched"

  def fetch(app_id, key_id) do
    case StreamAdminAPI.fetch_public_key(app_id, key_id) do
      {:ok, %{"key" => key, "algorithm" => algorithm}}
      when is_binary(key) and is_binary(algorithm) ->
        {:ok, key, algorithm}

      _ ->
        {:error, @error}
    end
  end
end
