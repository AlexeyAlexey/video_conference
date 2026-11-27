defmodule VideoConference.StreamServiceFixtures do
  @moduledoc """
  This module defines test helpers for creating
  entities via the `VideoConference.AdminPortal.StreamService` context.
  """

  alias VideoConference.AdminPortal.StreamService
  alias VideoConference.AdminPortal.StreamService.StreamServiceApp
  alias VideoConference.AdminPortal.StreamService.StreamServiceAppApiKey
  alias VideoConference.AdminPortal.StreamService.StreamServiceSigningKey
  alias VideoConference.Repo

  def unique_app_name, do: "app#{System.unique_integer([:positive])}"

  def valid_app_attributes(attrs \\ %{}) do
    Enum.into(attrs, %{
      "id" => Ecto.UUID.generate(),
      "name" => unique_app_name(),
      "host" => "https://stream.example.com"
    })
  end

  def app_fixture(attrs \\ %{}) do
    {:ok, %StreamServiceApp{} = app} =
      attrs
      |> valid_app_attributes()
      |> StreamService.create_app()

    app
  end

  @doc """
  Creates an enabled app — required for remote-credential resolution
  (`publish_signing_key`, `set_signing_key_id`, remote enable/disable/
  remove, and `self_credential`), which refuses disabled apps.
  """
  def enabled_app_fixture(attrs \\ %{}) do
    {:ok, %StreamServiceApp{} = app} = app_fixture(attrs) |> StreamService.enable_app()
    app
  end

  def unique_api_key_name, do: "key#{System.unique_integer([:positive])}"

  def valid_api_key_attributes(app, attrs \\ %{}) do
    Enum.into(attrs, %{
      "name" => unique_api_key_name(),
      "api_key" => "aak_#{Ecto.UUID.generate()}_secret",
      "enabled" => true,
      "stream_service_app_id" => app.id
    })
  end

  def api_key_fixture(app, attrs \\ %{}) do
    {:ok, %StreamServiceAppApiKey{} = api_key} =
      app
      |> valid_api_key_attributes(attrs)
      |> StreamService.create_api_key()

    api_key
  end

  def unique_signing_key_name, do: "skey#{System.unique_integer([:positive])}"

  def valid_signing_key_attributes(app, attrs \\ %{}) do
    Enum.into(attrs, %{
      "name" => unique_signing_key_name(),
      "key_id" => Ecto.UUID.generate(),
      "algorithm" => "RS256",
      "public_key" => "-----BEGIN PUBLIC KEY-----\nfixture\n-----END PUBLIC KEY-----",
      "private_key" => "-----BEGIN PRIVATE KEY-----\nfixture\n-----END PRIVATE KEY-----",
      "enabled" => true,
      "stream_service_app_id" => app.id
    })
  end

  # Inserts directly: `create_signing_key/1` checks a non-blank `key_id`
  # against the remote service, which fixtures bypass — the fixture's
  # `key_id` does not point at a real remote record.
  def signing_key_fixture(app, attrs \\ %{}) do
    {:ok, %StreamServiceSigningKey{} = signing_key} =
      %StreamServiceSigningKey{}
      |> StreamServiceSigningKey.changeset(valid_signing_key_attributes(app, attrs))
      |> Repo.insert()

    signing_key
  end
end
