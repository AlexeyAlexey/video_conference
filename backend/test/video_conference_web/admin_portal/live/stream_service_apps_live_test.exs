defmodule VideoConferenceWeb.AdminPortal.StreamServiceAppsLiveTest do
  use VideoConferenceWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import VideoConference.AdminPortalFixtures
  import VideoConference.StreamServiceFixtures

  alias VideoConference.AdminPortal.StreamService

  setup %{conn: conn} do
    admin = admin_fixture()
    %{conn: log_in_admin(conn, admin), admin: admin}
  end

  test "redirects unauthenticated visitors to the log-in page", %{conn: _conn} do
    conn = build_conn()

    assert {:error, {:redirect, %{to: "/admin/log-in"}}} =
             live(conn, "/admin/stream-service/apps")
  end

  test "links to stream service apps from the sidebar", %{conn: conn} do
    {:ok, lv, _html} = live(conn, "/admin/stream-service/apps")

    assert has_element?(
             lv,
             ~s|a#sidebar-stream-service-apps-link[href="/admin/stream-service/apps"]|
           )
  end

  test "lists all apps including disabled ones", %{conn: conn} do
    app = enabled_app_fixture(%{"name" => "prod", "host" => "https://prod.example.com"})
    other = enabled_app_fixture(%{"name" => "staging"})
    disabled = app_fixture(%{"name" => "old"})

    {:ok, lv, html} = live(conn, "/admin/stream-service/apps")

    assert html =~ "https://prod.example.com"
    assert has_element?(lv, "#app-row-#{app.id}")
    assert has_element?(lv, "#app-row-#{other.id}")
    assert has_element?(lv, "#app-row-#{disabled.id}")
  end

  test "adds an app through the modal", %{conn: conn} do
    {:ok, lv, _html} = live(conn, "/admin/stream-service/apps")

    lv |> element("#add-app") |> render_click()

    assert has_element?(lv, "#add-app-modal")

    id = Ecto.UUID.generate()

    lv
    |> form("#app-form",
      app: %{"id" => id, "name" => "new app", "host" => "https://new.example.com"}
    )
    |> render_submit()

    refute has_element?(lv, "#add-app-modal")

    created = StreamService.get_app!(id)
    assert created.name == "new app"
    assert created.host == "https://new.example.com"

    assert has_element?(lv, "#app-row-#{id}")
  end

  test "shows an inline error on a duplicate name", %{conn: conn} do
    app = app_fixture(%{"name" => "taken"})

    {:ok, lv, _html} = live(conn, "/admin/stream-service/apps")

    lv |> element("#add-app") |> render_click()

    html =
      lv
      |> form("#app-form",
        app: %{
          "id" => Ecto.UUID.generate(),
          "name" => "taken",
          "host" => "https://new.example.com"
        }
      )
      |> render_submit()

    assert html =~ "has already been taken"
    assert has_element?(lv, "#add-app-modal")

    refute Enum.any?(
             StreamService.list_apps(),
             &(&1.name == app.name and &1.id != app.id)
           )
  end

  test "shows an inline error on a malformed id", %{conn: conn} do
    {:ok, lv, _html} = live(conn, "/admin/stream-service/apps")

    lv |> element("#add-app") |> render_click()

    html =
      lv
      |> form("#app-form",
        app: %{
          "id" => "not-a-uuid",
          "name" => "new app",
          "host" => "https://new.example.com"
        }
      )
      |> render_submit()

    assert html =~ "must be a UUID"
    assert StreamService.list_apps() == []
  end

  test "shows an inline error on a host without a scheme", %{conn: conn} do
    {:ok, lv, _html} = live(conn, "/admin/stream-service/apps")

    lv |> element("#add-app") |> render_click()

    html =
      lv
      |> form("#app-form",
        app: %{
          "id" => Ecto.UUID.generate(),
          "name" => "new app",
          "host" => "stream.example.com"
        }
      )
      |> render_submit()

    assert html =~ "must be a full base URL"
    assert StreamService.list_apps() == []
  end

  test "renames an app through the modal", %{conn: conn} do
    app = app_fixture(%{"name" => "old name"})

    {:ok, lv, _html} = live(conn, "/admin/stream-service/apps")

    lv |> element("#rename-app-#{app.id}") |> render_click()

    assert has_element?(lv, "#rename-app-modal")

    lv
    |> form("#rename-app-form", rename_app: %{"name" => "new name"})
    |> render_submit()

    refute has_element?(lv, "#rename-app-modal")
    assert StreamService.get_app!(app.id).name == "new name"
    assert has_element?(lv, "#app-row-#{app.id}", "new name")
  end

  test "rename shows an inline error on a taken name", %{conn: conn} do
    app = app_fixture()
    _other = app_fixture(%{"name" => "taken"})

    {:ok, lv, _html} = live(conn, "/admin/stream-service/apps")

    lv |> element("#rename-app-#{app.id}") |> render_click()

    html =
      lv
      |> form("#rename-app-form", rename_app: %{"name" => "taken"})
      |> render_submit()

    assert html =~ "has already been taken"
    assert has_element?(lv, "#rename-app-modal")
  end

  test "edits the host through the modal without touching other fields",
       %{conn: conn} do
    app = app_fixture(%{"name" => "prod", "host" => "https://old.example.com"})

    {:ok, lv, _html} = live(conn, "/admin/stream-service/apps")

    lv |> element("#edit-host-#{app.id}") |> render_click()

    assert has_element?(lv, "#edit-host-modal")

    lv
    |> form("#edit-host-form", app_host: %{"host" => "https://new.example.com:8443"})
    |> render_submit()

    updated = StreamService.get_app!(app.id)
    assert updated.host == "https://new.example.com:8443"
    assert updated.name == "prod"
    assert updated.id == app.id
  end

  test "host edit shows an inline error on an invalid URL", %{conn: conn} do
    app = app_fixture()

    {:ok, lv, _html} = live(conn, "/admin/stream-service/apps")

    lv |> element("#edit-host-#{app.id}") |> render_click()

    html =
      lv
      |> form("#edit-host-form", app_host: %{"host" => "no-scheme"})
      |> render_submit()

    assert html =~ "must be a full base URL"
    assert has_element?(lv, "#edit-host-modal")
  end

  test "toggling the enabled checkbox enables and disables the app",
       %{conn: conn} do
    app = app_fixture()

    {:ok, lv, _html} = live(conn, "/admin/stream-service/apps")

    lv |> element("#enabled-app-#{app.id}") |> render_click()

    assert StreamService.get_app!(app.id).enabled == true
    assert has_element?(lv, "#enabled-app-#{app.id}[checked]")

    lv |> element("#enabled-app-#{app.id}") |> render_click()

    assert StreamService.get_app!(app.id).enabled == false
    refute has_element?(lv, "#enabled-app-#{app.id}[checked]")
  end

  test "apps cannot be removed — no delete control is rendered",
       %{conn: conn} do
    app = app_fixture()

    {:ok, lv, _html} = live(conn, "/admin/stream-service/apps")

    refute has_element?(lv, "#delete-app-#{app.id}")
    assert has_element?(lv, "#app-row-#{app.id}")
  end

  test "marks and unmarks an app as self", %{conn: conn} do
    app = app_fixture()

    {:ok, lv, _html} = live(conn, "/admin/stream-service/apps")

    assert has_element?(lv, "#mark-self-#{app.id}")
    refute has_element?(lv, "#self-marker-#{app.id}")

    lv |> element("#mark-self-#{app.id}") |> render_click()

    assert StreamService.get_app!(app.id).self == true
    assert has_element?(lv, "#self-marker-#{app.id}")
    assert has_element?(lv, "#unmark-self-#{app.id}")
    refute has_element?(lv, "#mark-self-#{app.id}")

    lv |> element("#unmark-self-#{app.id}") |> render_click()

    assert StreamService.get_app!(app.id).self == false
    refute has_element?(lv, "#self-marker-#{app.id}")
    assert has_element?(lv, "#mark-self-#{app.id}")
  end

  test "shows the self marker for a marked app", %{conn: conn} do
    app = app_fixture()
    other = app_fixture()
    {:ok, _} = StreamService.mark_app_self(app)

    {:ok, lv, _html} = live(conn, "/admin/stream-service/apps")

    assert has_element?(lv, "#self-marker-#{app.id}")
    refute has_element?(lv, "#self-marker-#{other.id}")
  end

  test "marking a second app as self surfaces the error", %{conn: conn} do
    app = app_fixture()
    other = app_fixture()
    {:ok, _} = StreamService.mark_app_self(app)

    {:ok, lv, _html} = live(conn, "/admin/stream-service/apps")

    html = lv |> element("#mark-self-#{other.id}") |> render_click()

    assert html =~ "only one app can be marked as self"
    assert StreamService.get_app!(other.id).self == false
    assert StreamService.get_app!(app.id).self == true
    refute has_element?(lv, "#self-marker-#{other.id}")
    assert has_element?(lv, "#self-marker-#{app.id}")
  end
end
