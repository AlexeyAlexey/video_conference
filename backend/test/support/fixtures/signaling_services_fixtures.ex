defmodule VideoConference.SignalingServicesFixtures do
  @moduledoc """
  This module defines test helpers for creating
  entities via the `VideoConference.AdminPortal.SignalingServices` context.
  """

  alias VideoConference.AdminPortal.SignalingServices
  alias VideoConference.AdminPortal.SignalingServices.SignalingServiceApp
  alias VideoConference.AdminPortal.SignalingServices.SignalingServiceAppApiKey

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
  Creates an enabled app — required for credential resolution
  (`has_enabled_api_key?`, `self_credential`), which refuses disabled
  apps.
  """
  def enabled_app_fixture(attrs \\ %{}) do
    {:ok, %SignalingServiceApp{} = app} = app_fixture(attrs) |> SignalingServices.enable_app()
    app
  end

  def unique_api_key_name, do: "key#{System.unique_integer([:positive])}"

  def valid_api_key_attributes(app, attrs \\ %{}) do
    Enum.into(attrs, %{
      "name" => unique_api_key_name(),
      "api_key" => "saak_#{Ecto.UUID.generate()}_secret",
      "enabled" => true,
      "signaling_service_app_id" => app.id
    })
  end

  def api_key_fixture(app, attrs \\ %{}) do
    {:ok, %SignalingServiceAppApiKey{} = api_key} =
      app
      |> valid_api_key_attributes(attrs)
      |> SignalingServices.create_api_key()

    api_key
  end
end
