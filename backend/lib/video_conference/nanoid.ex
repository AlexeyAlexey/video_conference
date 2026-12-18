defmodule VideoConference.Nanoid do
  @moduledoc """
  Generates URL-safe random identifiers ("nanoids").

  16 random bytes url-encode to exactly 22 characters from the
  `A-Za-z0-9_-` alphabet — 128-bit entropy.
  """

  @byte_size 16

  @doc """
  Returns a 22-character URL-safe identifier drawn from `A-Za-z0-9_-`.
  """
  def generate do
    Base.url_encode64(:crypto.strong_rand_bytes(@byte_size), padding: false)
  end
end
