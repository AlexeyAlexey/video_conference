defmodule VideoConferenceWeb.AdminPortal.SignalingServices.AppsLiveTest do
  use VideoConferenceWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import VideoConference.AdminPortalFixtures
  import VideoConference.SignalingServicesFixtures

  alias VideoConference.AdminPortal.SignalingServices

  setup %{conn: conn} do
    admin = admin_fixture()
    %{conn: log_in_admin(conn, admin), admin: admin}
  end

  test "redirects unauthenticated visitors to the log-in page", %{conn: _conn} do
    conn = build_conn()

    assert {:error, {:redirect, %{to: "/admin/log-in"}}} =
             live(conn, "/admin/signaling-service/apps")
  end

  test "links to signaling service apps from the sidebar", %{conn: conn} do
    {:ok, lv, _html} = live(conn, "/admin/signaling-service/apps")

    assert has_element?(
             lv,
             ~s|a#sidebar-signaling-service-apps-link[href="/admin/signaling-service/apps"]|
           )
  end

  test "lists all apps including disabled ones with channel labels", %{conn: conn} do
    app =
      enabled_app_fixture(%{
        "name" => "prod",
        "host" => "https://prod.example.com",
        "channel_name" => "phone_call"
      })

    other = enabled_app_fixture(%{"name" => "staging"})
    disabled = app_fixture(%{"name" => "old"})

    {:ok, lv, html} = live(conn, "/admin/signaling-service/apps")

    assert html =~ "https://prod.example.com"
    assert has_element?(lv, "#app-row-#{app.id}")
    assert has_element?(lv, "#app-row-#{other.id}")
    assert has_element?(lv, "#app-row-#{disabled.id}")

    assert has_element?(lv, "#app-channel-#{app.id}", "Phone call")
    assert has_element?(lv, "#app-channel-#{other.id}", "Shared link conference")
  end

  test "adds an app picking a channel from the dropdown", %{conn: conn} do
    {:ok, lv, _html} = live(conn, "/admin/signaling-service/apps")

    lv |> element("#add-app") |> render_click()

    assert has_element?(lv, "#add-app-modal")

    lv |> element("#channel-name-dropdown-button") |> render_click()
    assert has_element?(lv, "#channel-name-dropdown button", "Shared link conference")
    assert has_element?(lv, "#channel-name-dropdown button", "Phone call")

    lv
    |> element(~s|#channel-name-dropdown button[phx-value-id="phone_call"]|)
    |> render_click()

    assert has_element?(lv, ~s|input[name="app[channel_name]"][value="phone_call"]|)

    id = Ecto.UUID.generate()

    lv
    |> form("#app-form",
      app: %{
        "id" => id,
        "name" => "new app",
        "host" => "https://new.example.com",
        "description" => "created by test"
      }
    )
    |> render_submit()

    refute has_element?(lv, "#add-app-modal")

    created = SignalingServices.get_app!(id)
    assert created.name == "new app"
    assert created.host == "https://new.example.com"
    assert created.channel_name == "phone_call"
    assert created.description == "created by test"
    assert created.enabled == false
    assert created.self == false

    assert has_element?(lv, "#app-row-#{id}")
    assert has_element?(lv, "#app-channel-#{id}", "Phone call")
  end

  test "shows an inline error when no channel is picked", %{conn: conn} do
    {:ok, lv, _html} = live(conn, "/admin/signaling-service/apps")

    lv |> element("#add-app") |> render_click()

    lv
    |> form("#app-form",
      app: %{
        "id" => Ecto.UUID.generate(),
        "name" => "channel-less",
        "host" => "https://new.example.com"
      }
    )
    |> render_submit()

    assert has_element?(lv, "#channel-name-field p.text-error", "can't be blank")
    assert has_element?(lv, "#add-app-modal")
    assert SignalingServices.list_apps() == []
  end

  test "accepts a non-UUID string id through the modal", %{conn: conn} do
    {:ok, lv, _html} = live(conn, "/admin/signaling-service/apps")

    lv |> element("#add-app") |> render_click()

    lv |> element("#channel-name-dropdown-button") |> render_click()

    lv
    |> element(~s|#channel-name-dropdown button[phx-value-id="phone_call"]|)
    |> render_click()

    lv
    |> form("#app-form",
      app: %{
        "id" => "my-remote-app-1",
        "name" => "new app",
        "host" => "https://new.example.com"
      }
    )
    |> render_submit()

    refute has_element?(lv, "#add-app-modal")
    assert SignalingServices.get_app!("my-remote-app-1").name == "new app"
  end

  test "shows an inline error on a host without a scheme", %{conn: conn} do
    {:ok, lv, _html} = live(conn, "/admin/signaling-service/apps")

    lv |> element("#add-app") |> render_click()

    lv |> element("#channel-name-dropdown-button") |> render_click()

    lv
    |> element(~s|#channel-name-dropdown button[phx-value-id="phone_call"]|)
    |> render_click()

    html =
      lv
      |> form("#app-form",
        app: %{
          "id" => Ecto.UUID.generate(),
          "name" => "new app",
          "host" => "signaling.example.com"
        }
      )
      |> render_submit()

    assert html =~ "must be a full base URL"
    assert SignalingServices.list_apps() == []
  end

  test "renames an app through the modal without touching the channel", %{conn: conn} do
    app = app_fixture(%{"name" => "old name", "channel_name" => "phone_call"})

    {:ok, lv, _html} = live(conn, "/admin/signaling-service/apps")

    lv |> element("#rename-app-#{app.id}") |> render_click()

    assert has_element?(lv, "#rename-app-modal")

    lv
    |> form("#rename-app-form", rename_app: %{"name" => "new name"})
    |> render_submit()

    refute has_element?(lv, "#rename-app-modal")

    updated = SignalingServices.get_app!(app.id)
    assert updated.name == "new name"
    assert updated.channel_name == "phone_call"
    assert has_element?(lv, "#app-row-#{app.id}", "new name")
  end

  test "edits the description through the modal", %{conn: conn} do
    app = app_fixture(%{"description" => "old desc", "channel_name" => "phone_call"})

    {:ok, lv, _html} = live(conn, "/admin/signaling-service/apps")

    lv |> element("#edit-description-#{app.id}") |> render_click()

    assert has_element?(lv, "#edit-description-modal")

    lv
    |> form("#edit-description-form",
      app_description: %{"description" => "updated desc"}
    )
    |> render_submit()

    updated = SignalingServices.get_app!(app.id)
    assert updated.description == "updated desc"
    assert updated.channel_name == "phone_call"

    refute has_element?(lv, "#edit-description-modal")
  end

  test "edits the host through the modal without touching other fields",
       %{conn: conn} do
    app =
      app_fixture(%{
        "name" => "prod",
        "host" => "https://old.example.com",
        "channel_name" => "phone_call"
      })

    {:ok, lv, _html} = live(conn, "/admin/signaling-service/apps")

    lv |> element("#edit-host-#{app.id}") |> render_click()

    assert has_element?(lv, "#edit-host-modal")

    lv
    |> form("#edit-host-form", app_host: %{"host" => "https://new.example.com:8443"})
    |> render_submit()

    updated = SignalingServices.get_app!(app.id)
    assert updated.host == "https://new.example.com:8443"
    assert updated.name == "prod"
    assert updated.id == app.id
    assert updated.channel_name == "phone_call"
  end

  test "host edit shows an inline error on an invalid URL", %{conn: conn} do
    app = app_fixture()

    {:ok, lv, _html} = live(conn, "/admin/signaling-service/apps")

    lv |> element("#edit-host-#{app.id}") |> render_click()

    html =
      lv
      |> form("#edit-host-form", app_host: %{"host" => "no-scheme"})
      |> render_submit()

    assert html =~ "must be a full base URL"
    assert has_element?(lv, "#edit-host-modal")
  end

  test "truncates descriptions longer than 50 characters with an expandable control",
       %{conn: conn} do
    long = String.duplicate("a", 60) <> " tail"
    app = app_fixture(%{"description" => long})
    short = app_fixture(%{"description" => "short desc"})

    {:ok, lv, _html} = live(conn, "/admin/signaling-service/apps")

    assert has_element?(
             lv,
             "#app-description-short-#{app.id}",
             String.slice(long, 0, 50)
           )

    assert has_element?(lv, "#app-description-full-#{app.id}.hidden", long)
    assert has_element?(lv, "#app-description-#{app.id}[phx-click]")

    # short descriptions render as plain text without a toggle
    assert has_element?(lv, "#app-row-#{short.id}", "short desc")
    refute has_element?(lv, "#app-description-#{short.id}")
  end

  test "toggling the enabled checkbox enables and disables the app",
       %{conn: conn} do
    app = app_fixture()

    {:ok, lv, _html} = live(conn, "/admin/signaling-service/apps")

    lv |> element("#enabled-app-#{app.id}") |> render_click()

    assert SignalingServices.get_app!(app.id).enabled == true
    assert has_element?(lv, "#enabled-app-#{app.id}[checked]")

    lv |> element("#enabled-app-#{app.id}") |> render_click()

    assert SignalingServices.get_app!(app.id).enabled == false
    refute has_element?(lv, "#enabled-app-#{app.id}[checked]")
  end

  test "apps cannot be removed — no delete control is rendered",
       %{conn: conn} do
    app = app_fixture()

    {:ok, lv, _html} = live(conn, "/admin/signaling-service/apps")

    refute has_element?(lv, "#delete-app-#{app.id}")
    assert has_element?(lv, "#app-row-#{app.id}")
  end

  test "marks and unmarks an app as self", %{conn: conn} do
    app = app_fixture()

    {:ok, lv, _html} = live(conn, "/admin/signaling-service/apps")

    assert has_element?(lv, "#mark-self-#{app.id}")
    refute has_element?(lv, "#self-marker-#{app.id}")

    lv |> element("#mark-self-#{app.id}") |> render_click()

    assert SignalingServices.get_app!(app.id).self == true
    assert has_element?(lv, "#self-marker-#{app.id}")
    assert has_element?(lv, "#unmark-self-#{app.id}")
    refute has_element?(lv, "#mark-self-#{app.id}")

    lv |> element("#unmark-self-#{app.id}") |> render_click()

    assert SignalingServices.get_app!(app.id).self == false
    refute has_element?(lv, "#self-marker-#{app.id}")
    assert has_element?(lv, "#mark-self-#{app.id}")
  end

  test "shows the self marker for a marked app", %{conn: conn} do
    app = app_fixture()
    other = app_fixture()
    {:ok, _} = SignalingServices.mark_app_self(app)

    {:ok, lv, _html} = live(conn, "/admin/signaling-service/apps")

    assert has_element?(lv, "#self-marker-#{app.id}")
    refute has_element?(lv, "#self-marker-#{other.id}")
  end

  test "self apps on different channels coexist in the list", %{conn: conn} do
    app = app_fixture(%{"channel_name" => "shared_link_conference"})
    other = app_fixture(%{"channel_name" => "phone_call"})
    {:ok, _} = SignalingServices.mark_app_self(app)
    {:ok, _} = SignalingServices.mark_app_self(other)

    {:ok, lv, _html} = live(conn, "/admin/signaling-service/apps")

    assert has_element?(lv, "#self-marker-#{app.id}")
    assert has_element?(lv, "#self-marker-#{other.id}")
  end

  test "marking a second app self on the same channel surfaces the error",
       %{conn: conn} do
    app = app_fixture(%{"channel_name" => "phone_call"})
    other = app_fixture(%{"channel_name" => "phone_call"})
    {:ok, _} = SignalingServices.mark_app_self(app)

    {:ok, lv, _html} = live(conn, "/admin/signaling-service/apps")

    html = lv |> element("#mark-self-#{other.id}") |> render_click()

    assert html =~ "only one app per channel can be marked as self"
    assert SignalingServices.get_app!(other.id).self == false
    assert SignalingServices.get_app!(app.id).self == true
    refute has_element?(lv, "#self-marker-#{other.id}")
    assert has_element?(lv, "#self-marker-#{app.id}")
  end

  test "each row has an actions menu with an API Keys item that navigates to that app's api keys page",
       %{conn: conn} do
    app = app_fixture()

    {:ok, lv, _html} = live(conn, "/admin/signaling-service/apps")

    assert has_element?(lv, "#app-actions-button-#{app.id}")
    assert has_element?(lv, "#app-actions-menu-#{app.id}")

    api_keys_path = "/admin/signaling-service/apps/api-keys?app_id=#{app.id}"

    assert {:error, {:live_redirect, %{to: ^api_keys_path}}} =
             lv |> element("#api-keys-app-#{app.id}") |> render_click()
  end
end
