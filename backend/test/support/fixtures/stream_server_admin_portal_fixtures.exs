defmodule VideoConference.StreamServerAdminPortalFixtures do
  @moduledoc """
  This module defines test helpers for creating
  entities via the `VideoConference.StreamServerAdminPortal` contexts.
  """

  alias VideoConference.StreamServerAdminPortal.Accounts
  alias VideoConference.StreamServerAdminPortal.Accounts.{Admin, Scope}
  alias VideoConference.StreamServerAdminPortal.Applications

  alias VideoConference.StreamServerAdminPortal.Applications.{
    ApiKey,
    Application,
    StreamServerPublicKey
  }

  alias VideoConference.StreamServerAdminPortal.SigningKeys
  alias VideoConference.StreamServerAdminPortal.SigningKeys.SigningKey
  alias VideoConference.StreamServerAdminPortal.StreamServers
  alias VideoConference.StreamServerAdminPortal.StreamServers.ApiKey, as: StreamServerApiKey
  alias VideoConference.StreamServerAdminPortal.StreamServers.StreamServer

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
  def unique_api_key_name, do: "api-key-#{System.unique_integer([:positive])}"

  def application_fixture(attrs \\ %{}) do
    {:ok, %Application{} = application} =
      attrs
      |> Enum.into(%{"name" => unique_application_name()})
      |> Applications.create_application()

    application
  end

  def api_key_fixture(%Application{} = application, attrs \\ %{}) do
    {:ok, %ApiKey{} = api_key} =
      attrs
      |> Enum.into(%{"name" => unique_api_key_name()})
      |> Map.put("application_id", application.id)
      |> Applications.create_api_key()

    api_key
  end

  @doc """
  Returns `{api_key, plaintext_secret}` — the secret is only available
  at creation time, so callers that authenticate with it need this
  pair.
  """
  def api_key_with_secret_fixture(%Application{} = application, attrs \\ %{}) do
    api_key = api_key_fixture(application, attrs)
    {api_key, api_key.plaintext_key}
  end

  def unique_stream_server_public_key_name,
    do: "key-#{System.unique_integer([:positive])}"

  def valid_public_key_pem,
    do: "-----BEGIN PUBLIC KEY-----\nfake-public-key\n-----END PUBLIC KEY-----"

  def stream_server_public_key_fixture(%Application{} = application, attrs \\ %{}) do
    {:ok, %StreamServerPublicKey{} = key} =
      attrs
      |> Enum.into(%{
        "name" => unique_stream_server_public_key_name(),
        "key" => valid_public_key_pem(),
        "algorithm" => "RS256",
        "enabled" => true
      })
      |> Map.put("application_id", application.id)
      |> Applications.create_stream_server_public_key()

    key
  end

  def unique_stream_server_name, do: "stream-server-#{System.unique_integer([:positive])}"

  def stream_server_fixture(attrs \\ %{}) do
    name = unique_stream_server_name()

    {:ok, %StreamServer{} = stream_server} =
      attrs
      |> Enum.into(%{"name" => name, "host" => "#{name}.example.test"})
      |> StreamServers.create_stream_server()

    stream_server
  end

  def unique_stream_server_api_key_name,
    do: "stream-server-api-key-#{System.unique_integer([:positive])}"

  def stream_server_api_key_fixture(%StreamServer{} = stream_server, attrs \\ %{}) do
    {:ok, %StreamServerApiKey{} = api_key} =
      attrs
      |> Enum.into(%{"name" => unique_stream_server_api_key_name()})
      |> Map.put("stream_server_id", stream_server.id)
      |> StreamServers.create_stream_server_api_key()

    api_key
  end

  @doc """
  Returns `{api_key, plaintext_secret}` — the secret is only available
  at creation time, so callers that authenticate with it need this
  pair.
  """
  def stream_server_api_key_with_secret_fixture(%StreamServer{} = stream_server, attrs \\ %{}) do
    api_key = stream_server_api_key_fixture(stream_server, attrs)
    {api_key, api_key.plaintext_key}
  end

  def unique_signing_key_name, do: "signing-key-#{System.unique_integer([:positive])}"

  @doc """
  Returns `{public_pem, private_pem}` — a freshly generated key pair
  for the given supported algorithm, for tests that paste a real pair.
  """
  def signing_key_pair_fixture(algorithm \\ "RS256") do
    SigningKeys.generate_key_pair(algorithm)
  end

  @doc """
  Registers a signing key backed by a real generated pair — the pair
  validation in the create changeset rejects fixture PEMs that are not
  an actual matching public/private pair.
  """
  def signing_key_fixture(attrs \\ %{}) do
    {public_pem, private_pem} = signing_key_pair_fixture("RS256")

    {:ok, %SigningKey{} = signing_key} =
      attrs
      |> Enum.into(%{
        "name" => unique_signing_key_name(),
        "algorithm" => "RS256",
        "public_key" => public_pem,
        "private_key" => private_pem,
        "enabled" => true
      })
      |> SigningKeys.create_signing_key()

    signing_key
  end
end
