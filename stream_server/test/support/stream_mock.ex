defmodule StreamServer.StreamMock do
  # WebTransport stream ids are plain non-negative integers.
  def mock_stream(id \\ 0) when is_integer(id) and id >= 0, do: id
end
