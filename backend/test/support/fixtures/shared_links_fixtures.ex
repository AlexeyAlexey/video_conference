defmodule VideoConference.TelephoneSwitchboard.SharedLinksFixtures do
  # import Ecto.Query
  alias VideoConference.Nanoid
  alias VideoConference.Repo

  alias VideoConference.TelephoneSwitchboard.SharedLinks.SharedLink

  def create_shared_link(attrs) when is_map(attrs) do
    attrs =
      if Map.has_key?(attrs, "link_id") or Map.has_key?(attrs, :link_id) do
        attrs
      else
        Map.put(attrs, "link_id", generate_shared_link_link_id())
      end

    opts = []

    opts =
      if attrs["password_required"] || attrs[:password_required] do
        Keyword.put(opts, :password_required, true)
      else
        opts
      end

    {:ok, shared_link} =
      %SharedLink{}
      |> SharedLink.changeset(attrs, opts)
      |> Repo.insert()

    shared_link
  end

  def generate_shared_link_link_id, do: Nanoid.generate()

  def generate_shared_link_id, do: System.unique_integer([:positive, :monotonic])
end
