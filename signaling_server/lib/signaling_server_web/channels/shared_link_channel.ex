defmodule SignalingServerWeb.SharedLinkChannel do
  use SignalingServerWeb, :channel

  alias SignalingServer.SharedLink.{ChannelState, Participant, Token}

  @impl true
  def join("shared_link_conference:" <> conference_id, %{"token" => token} = params, socket) do
    with {:ok, claims} <- Token.verify(token, conference_id),
         true <- Participant.optional_params_valid?(params),
         {:ok, roster} <-
           ChannelState.join(
             conference_id,
             claims["participant_id"],
             self(),
             Participant.from_params(params)
           ) do
      socket =
        socket
        |> assign(:conference_id, conference_id)
        |> assign(:participant_id, claims["participant_id"])

      {:ok, %{participants: roster}, socket}
    else
      _ -> {:error, %{reason: "unauthorized"}}
    end
  end

  def join(_topic, _payload, _socket), do: {:error, %{reason: "unauthorized"}}

  @impl true
  def handle_in("participant_name_updated", %{"name" => name}, socket) do
    case ChannelState.set_name(conference_id(socket), participant_id(socket), name) do
      :ok -> {:noreply, socket}
      {:error, reason} -> {:reply, {:error, %{reason: reason}}, socket}
    end
  end

  def handle_in("audio_muted", _payload, socket) do
    ChannelState.set_audio_muted(conference_id(socket), participant_id(socket), true)
    {:noreply, socket}
  end

  def handle_in("audio_unmuted", _payload, socket) do
    ChannelState.set_audio_muted(conference_id(socket), participant_id(socket), false)
    {:noreply, socket}
  end

  def handle_in("video_muted", _payload, socket) do
    ChannelState.set_video_muted(conference_id(socket), participant_id(socket), true)
    {:noreply, socket}
  end

  def handle_in("video_unmuted", _payload, socket) do
    ChannelState.set_video_muted(conference_id(socket), participant_id(socket), false)
    {:noreply, socket}
  end

  # ChannelState broadcasts participant events to the conference topic as
  # {:shared_link_event, event, payload}; each channel pushes them to its
  # client unless it is the event's own participant (no self-echo).
  @impl true
  def handle_info({:shared_link_event, event, %{participant_id: sender_id} = payload}, socket) do
    if sender_id == participant_id(socket) do
      {:noreply, socket}
    else
      push(socket, event, payload)
      {:noreply, socket}
    end
  end

  def handle_info(_message, socket), do: {:noreply, socket}

  defp conference_id(socket), do: socket.assigns.conference_id
  defp participant_id(socket), do: socket.assigns.participant_id
end
