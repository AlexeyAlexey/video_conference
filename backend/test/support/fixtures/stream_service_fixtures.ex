defmodule VideoConference.StreamServiceFixtures do
  @moduledoc """
  This module defines test helpers for creating
  entities via the `VideoConference.AdminPortal.StreamService` context.
  """

  import ExUnit.Callbacks
  import Plug.Conn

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

  @doc """
  Registers a self stream service app with an enabled API key — the
  credential resolved for remote stream service calls — and an enabled
  published signing key backed by a real key pair, the signer of issued
  auth tokens. Returns `{app, signing_key}`.
  """
  def self_app_fixture do
    app = enabled_app_fixture(%{"host" => "https://self.example.com"})
    api_key_fixture(app, %{"api_key" => "aak_self_secret"})
    {:ok, _} = StreamService.mark_app_self(app)
    {app, real_signing_key_fixture(app)}
  end

  def real_signing_key_fixture(app, attrs \\ %{}) do
    {public_pem, private_pem} = StreamService.generate_key_pair("RS256")

    signing_key_fixture(
      app,
      Map.merge(%{"public_key" => public_pem, "private_key" => private_pem}, attrs)
    )
  end

  @doc """
  Stubs the remote stream service REST API: `plug` is a `Req` plug
  receiving each request `conn`.
  """
  def stub_remote(plug) do
    Application.put_env(:video_conference, :stream_service_rest_api, plug: plug)

    on_exit(fn ->
      Application.delete_env(:video_conference, :stream_service_rest_api)
    end)
  end

  @doc """
  Stubs the remote connection-info endpoint. `responder` receives the
  request's "keys" list and returns `{status, body}`; the request is
  reported to the test process as `{:remote_request, detail}`.
  """
  def stub_connection_info(responder) do
    stub_remote(fn conn ->
      {:ok, raw_body, conn} = read_body(conn)

      send(
        self(),
        {:remote_request,
         %{
           method: conn.method,
           request_path: conn.request_path,
           x_api_key: get_req_header(conn, "x-api-key"),
           body: Jason.decode!(raw_body)
         }}
      )

      {status, body} = responder.(Jason.decode!(raw_body)["keys"])

      conn
      |> put_resp_content_type("application/json")
      |> send_resp(status, body)
    end)
  end

  @doc """
  Stubs the remote connection-credentials endpoint. `responder`
  receives the decoded request body and returns `{status, body}`; the
  request is reported to the test process as `{:remote_request,
  detail}`.
  """
  def stub_connection_credentials(responder) do
    stub_remote(fn conn ->
      {:ok, raw_body, conn} = read_body(conn)
      body = Jason.decode!(raw_body)

      send(
        self(),
        {:remote_request,
         %{
           method: conn.method,
           request_path: conn.request_path,
           x_api_key: get_req_header(conn, "x-api-key"),
           body: body
         }}
      )

      {status, resp_body} = responder.(body)

      conn
      |> put_resp_content_type("application/json")
      |> send_resp(status, resp_body)
    end)
  end

  @doc """
  Answers one credential entry per requested connection-credentials
  key — `uri` names a per-stream-type server with the token embedded
  in its `auth_token` param, so tests can assert the verbatim
  per-type mapping.
  """
  def connection_credentials_response(keys, cert_hash \\ "hash") do
    {200,
     Jason.encode!(
       for key <- keys do
         %{
           "key" => key["key"],
           "country_code" => key["country_code"],
           "stream_type" => key["stream_type"],
           "uri" =>
             "https://#{key["stream_type"]}.stream.example.com?auth_token=tok-#{key["stream_type"]}",
           "token" => "tok-#{key["stream_type"]}",
           "cert_hash" => cert_hash
         }
       end
     )}
  end

  @doc """
  Answers one resolved entry per requested key — `url` names a
  per-key server so tests can assert per-type mapping.
  """
  def connection_info_response(keys, cert_hash \\ "hash") do
    {200,
     Jason.encode!(
       for key <- keys do
         %{
           "key" => key["key"],
           "country_code" => key["country_code"],
           "url" => "https://#{key["key"]}.stream.example.com",
           "cert_hash" => cert_hash
         }
       end
     )}
  end
end
