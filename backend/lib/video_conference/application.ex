defmodule VideoConference.Application do
  # See https://hexdocs.pm/elixir/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    children = [
      VideoConferenceWeb.Telemetry,
      VideoConference.Repo,
      VideoConference.StreamServerAdminPortal.Repo,
      VideoConference.SignalingServerAdminPortal.Repo,
      VideoConference.StreamServerAdminPortal.EventStore.ListenersSupervisor,
      VideoConference.SignalingServerAdminPortal.EventStore.ListenersSupervisor,
      {DNSCluster, query: Application.get_env(:video_conference, :dns_cluster_query) || :ignore},
      {Phoenix.PubSub, name: VideoConference.PubSub},
      # Start a worker by calling: VideoConference.Worker.start_link(arg)
      # {VideoConference.Worker, arg},
      # Start to serve requests, typically the last entry
      VideoConferenceWeb.Endpoint
    ]

    # See https://hexdocs.pm/elixir/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: VideoConference.Supervisor]

    with {:ok, pid} <- Supervisor.start_link(children, opts) do
      VideoConference.StreamServerAdminPortal.EventStore.ListenersSupervisor.start_configured_listeners()

      VideoConference.SignalingServerAdminPortal.EventStore.ListenersSupervisor.start_configured_listeners()

      {:ok, pid}
    end
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  @impl true
  def config_change(changed, _new, removed) do
    VideoConferenceWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end
