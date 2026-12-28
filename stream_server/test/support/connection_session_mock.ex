defmodule StreamServer.ConnectionSessionMock do
  def mock_connection_session(path: path, auth_token: auth_token) do
    %{
      path: "#{path}?auth_token=#{URI.encode(auth_token)}",
      authority: "localhost",
      headers: [{<<"origin">>, <<"http://localhost">>}]
    }
  end
end
