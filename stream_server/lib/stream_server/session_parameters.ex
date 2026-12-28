defmodule StreamServer.SessionParameters do
  def parse(%{path: "/"}) do
    {:ok, %{path: "/", params: %{}}}
  end

  def parse(%{path: path}) do
    parse(path)
  end

  def parse("/"), do: {:ok, %{path: "/", params: %{}}}

  def parse(path) when is_binary(path) do
    uri = URI.parse(path)
    params = URI.decode_query(uri.query || "")

    {:ok, %{path: path, params: params}}
  end
end
