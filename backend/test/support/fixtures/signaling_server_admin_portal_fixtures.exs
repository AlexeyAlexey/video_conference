defmodule VideoConference.SignalingServerAdminPortalFixtures do
  @moduledoc """
  This module defines test helpers for creating
  entities via the `VideoConference.SignalingServerAdminPortal` contexts.
  """

  alias VideoConference.SignalingServerAdminPortal.Accounts
  alias VideoConference.SignalingServerAdminPortal.Accounts.{Admin, Scope}
  alias VideoConference.SignalingServerAdminPortal.Applications
  alias VideoConference.SignalingServerAdminPortal.Applications.Application
  alias VideoConference.SignalingServerAdminPortal.SignalingServers
  alias VideoConference.SignalingServerAdminPortal.SignalingServers.SignalingServer

  def unique_admin_email, do: "admin#{System.unique_integer([:positive])}@example.com"
  def valid_admin_password, do: "hello world!"

  def valid_admin_attributes(attrs \\ %{}) do
    Enum.into(attrs, %{
      "email" => unique_admin_email(),
      "password" => valid_admin_password(),
      "password_confirmation" => valid_admin_password()
    })
  end

  def admin_fixture(attrs \\ %{}) do
    {:ok, %Admin{} = admin} =
      attrs
      |> valid_admin_attributes()
      |> Accounts.register_admin()

    admin
  end

  def admin_scope_fixture(admin) do
    Scope.for(admin)
  end

  def unique_application_name, do: "application-#{System.unique_integer([:positive])}"

  def application_fixture(attrs \\ %{}) do
    {:ok, %Application{} = application} =
      attrs
      |> Enum.into(%{
        "name" => unique_application_name(),
        "channel_name" => "shared_link_conference"
      })
      |> Applications.create_application()

    application
  end

  def unique_signaling_server_name,
    do: "signaling-server-#{System.unique_integer([:positive])}"

  def signaling_server_fixture(attrs \\ %{}) do
    name = unique_signaling_server_name()

    {:ok, %SignalingServer{} = signaling_server} =
      attrs
      |> Enum.into(%{"name" => name, "host" => "#{name}.example.test"})
      |> SignalingServers.create_signaling_server()

    signaling_server
  end
end
