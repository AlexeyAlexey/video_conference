defmodule SignalingServer.Application do
  # See https://hexdocs.pm/elixir/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    children = [
      SignalingServerWeb.Telemetry,
      SignalingServer.Repo,
      {Ecto.Migrator,
       repos: Application.fetch_env!(:signaling_server, :ecto_repos), skip: skip_migrations?()},
      {DNSCluster, query: Application.get_env(:signaling_server, :dns_cluster_query) || :ignore},
      {Phoenix.PubSub, name: SignalingServer.PubSub},
      {Registry, keys: :unique, name: SignalingServer.SharedLink.Registry},
      {DynamicSupervisor, name: SignalingServer.SharedLink.ChannelStateSupervisor},
      SignalingServer.Auth.PublicKeyCache,
      # Start a worker by calling: SignalingServer.Worker.start_link(arg)
      # {SignalingServer.Worker, arg},
      # Start to serve requests, typically the last entry
      SignalingServerWeb.Endpoint
    ]

    # See https://hexdocs.pm/elixir/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: SignalingServer.Supervisor]
    Supervisor.start_link(children, opts)
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  @impl true
  def config_change(changed, _new, removed) do
    SignalingServerWeb.Endpoint.config_change(changed, removed)
    :ok
  end

  defp skip_migrations?() do
    # By default, sqlite migrations are run when using a release
    System.get_env("RELEASE_NAME") == nil
  end
end
