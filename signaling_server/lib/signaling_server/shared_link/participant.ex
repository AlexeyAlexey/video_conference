defmodule SignalingServer.SharedLink.Participant do
  @moduledoc """
  A participant entry in a shared-link conference roster.
  """

  defstruct [:id, :name, audio_muted: false, video_muted: false]

  @type t :: %__MODULE__{
          id: integer(),
          name: binary() | nil,
          audio_muted: boolean(),
          video_muted: boolean()
        }

  @max_name_length 150

  @doc """
  Returns true when `name` is a string of at most #{@max_name_length}
  characters.
  """
  def name_valid?(name), do: is_binary(name) and String.length(name) <= @max_name_length

  # Optional join params that seed a participant's roster state at join:
  # param name => {struct field, type predicate}.
  @param_attrs %{
    "participant_name" => {:name, &__MODULE__.name_valid?/1},
    "audio_muted" => {:audio_muted, &is_boolean/1},
    "video_muted" => {:video_muted, &is_boolean/1}
  }

  @doc """
  Returns true when every optional param present in `params` has the expected
  type (see `@param_attrs`). Params absent from the map are ignored.
  """
  def optional_params_valid?(params) when is_map(params) do
    Enum.all?(@param_attrs, fn {param, {_field, valid?}} ->
      not Map.has_key?(params, param) or valid?.(params[param])
    end)
  end

  @doc """
  Extracts the supported optional params (see `@param_attrs`) from the channel
  join `params` into a map of `t` struct fields, for seeding a roster entry.
  """
  def from_params(params) when is_map(params) do
    for {param, {field, _valid?}} <- @param_attrs,
        Map.has_key?(params, param),
        into: %{},
        do: {field, params[param]}
  end

  @doc """
  Serializes a roster entry for join replies.
  """
  def to_map(%__MODULE__{} = participant) do
    %{
      participant_id: participant.id,
      participant_name: participant.name,
      audio_muted: participant.audio_muted,
      video_muted: participant.video_muted
    }
  end
end
