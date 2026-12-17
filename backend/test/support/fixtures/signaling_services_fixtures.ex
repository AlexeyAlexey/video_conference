defmodule VideoConference.SignalingServicesFixtures do
  @moduledoc """
  This module defines test helpers for creating
  entities via the `VideoConference.AdminPortal.SignalingServices` context.
  """

  alias VideoConference.AdminPortal.SignalingServices
  alias VideoConference.AdminPortal.SignalingServices.SignalingServiceApp

  def unique_app_name, do: "app#{System.unique_integer([:positive])}"

  def valid_app_attributes(attrs \\ %{}) do
    Enum.into(attrs, %{
      "id" => Ecto.UUID.generate(),
      "name" => unique_app_name(),
      "host" => "https://signaling.example.com",
      "channel_name" => "shared_link_conference"
    })
  end

  def app_fixture(attrs \\ %{}) do
    {:ok, %SignalingServiceApp{} = app} =
      attrs
      |> valid_app_attributes()
      |> SignalingServices.create_app()

    app
  end

  @doc """
  Creates an enabled app.
  """
  def enabled_app_fixture(attrs \\ %{}) do
    {:ok, %SignalingServiceApp{} = app} = app_fixture(attrs) |> SignalingServices.enable_app()
    app
  end
end
