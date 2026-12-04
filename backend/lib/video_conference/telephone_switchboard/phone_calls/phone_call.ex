defmodule VideoConference.TelephoneSwitchboard.PhoneCalls.PhoneCall do
  use Ecto.Schema
  import Ecto.Changeset

  alias VideoConference.StreamServers.Countries

  schema "phone_calls" do
    field :called_at, SqliteUnixMilliTimestampEctoType
    field :country, :string
  end

  def changeset(call, attrs, _opts \\ []) do
    call
    |> cast(attrs, [:called_at, :country])
    |> validate_required([:called_at])
    |> validate_inclusion(:country, Countries.codes())
  end

  def country(%__MODULE__{country: country}) when is_nil(country), do: "any"
  def country(%__MODULE__{country: country}), do: country
end
