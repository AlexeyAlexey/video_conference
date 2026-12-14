defmodule VideoConferenceWeb.SignalingServerAdminPortal.ApplicationHelpers do
  @moduledoc """
  Presentation helpers for signaling server admin portal applications:
  human-friendly `channel_name` labels and `{label, value}` options for
  `VideoConferenceWeb.DropdownComponent`.
  """

  alias VideoConference.SignalingServerAdminPortal.Applications.Application

  @channel_name_labels %{
    "shared_link_conference" => "Shared link conference",
    "phone_call" => "Phone call"
  }

  @doc """
  Returns `{label, value}` pairs for the channel names, ready for
  `VideoConferenceWeb.DropdownComponent`.
  """
  def channel_name_options do
    for channel_name <- Application.channel_names(),
        do: {channel_name_label(channel_name), channel_name}
  end

  @doc """
  Returns the human-friendly label for a channel name.
  """
  def channel_name_label(channel_name),
    do: Map.get(@channel_name_labels, channel_name, to_string(channel_name))
end
