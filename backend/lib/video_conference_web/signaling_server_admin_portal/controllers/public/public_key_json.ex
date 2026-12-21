defmodule VideoConferenceWeb.SignalingServerAdminPortal.Public.PublicKeyJSON do
  @moduledoc """
  Renders the `public-key` response — `%{id, key, algorithm}` for the
  requested signing key.
  """

  def show(%{key: key}) do
    %{
      id: key.id,
      key: key.public_key,
      algorithm: key.algorithm
    }
  end
end
