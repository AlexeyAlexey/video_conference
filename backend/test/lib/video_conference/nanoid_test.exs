defmodule VideoConference.NanoidTest do
  use ExUnit.Case, async: true

  alias VideoConference.Nanoid

  test "generate/0 returns a 22-character URL-safe id" do
    assert Nanoid.generate() =~ ~r/^[A-Za-z0-9_-]{22}$/
  end
end
