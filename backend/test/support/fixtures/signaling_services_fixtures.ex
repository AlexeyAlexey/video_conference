defmodule VideoConference.SignalingServicesFixtures do
  @moduledoc """
  This module defines test helpers for creating
  entities via the `VideoConference.AdminPortal.SignalingServices` context.
  """

  import ExUnit.Callbacks
  import Plug.Conn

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

  @doc """
  Registers a self `shared_link_conference` signaling service app with an
  enabled API key — the credential resolved for remote signaling service
  calls. Returns the app.
  """
  def self_app_fixture do
    app = enabled_app_fixture(%{"host" => "https://self.example.com"})
    api_key_fixture(app, %{"api_key" => "saak_self_secret"})
    {:ok, _} = SignalingServices.mark_app_self(app)
    app
  end

  @doc """
  Stubs the remote signaling service REST API: `plug` is a `Req` plug
  receiving each request `conn`.
  """
  def stub_remote(plug) do
    Application.put_env(:video_conference, :signaling_service_rest_api, plug: plug)

    on_exit(fn ->
      Application.delete_env(:video_conference, :signaling_service_rest_api)
    end)
  end

  @doc """
  Stubs the remote shared-link-connection-credentials endpoint.
  `responder` receives the decoded request body and returns
  `{status, body}`; the request is reported to the test process as
  `{:remote_request, detail}`.
  """
  def stub_shared_link_credentials(responder) do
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
end
