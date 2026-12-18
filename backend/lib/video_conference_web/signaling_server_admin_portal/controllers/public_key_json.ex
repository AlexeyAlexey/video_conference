defmodule VideoConferenceWeb.SignalingServerAdminPortal.PublicKeyJSON do
  @moduledoc """
  Renders the `public-key` response — `%{public_key_id, key,
  algorithm}` for the requested signing key.
  """

  def show(%{key: key}) do
    %{
      public_key_id: key.id,
      key: key.public_key,
      algorithm: key.algorithm
    }
  end
end
