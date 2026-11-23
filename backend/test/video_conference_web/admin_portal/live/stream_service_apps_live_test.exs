defmodule VideoConferenceWeb.AdminPortal.StreamServiceAppsLiveTest do
  use VideoConferenceWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import VideoConference.AdminPortalFixtures
  import VideoConference.StreamServiceFixtures

  alias VideoConference.AdminPortal.StreamService
  alias VideoConference.AdminPortal.StreamService.StreamServiceAppApiKey
  alias VideoConference.Repo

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

  test "lists all non-deleted apps", %{conn: conn} do
    app = app_fixture(%{"name" => "prod", "host" => "https://prod.example.com"})
    other = app_fixture(%{"name" => "staging"})
    deleted = app_fixture(%{"name" => "old"})
    {:ok, _} = StreamService.delete_app(deleted)

    {:ok, lv, html} = live(conn, "/admin/stream-service/apps")

    assert html =~ "https://prod.example.com"
    assert has_element?(lv, "#app-row-#{app.id}")
    assert has_element?(lv, "#app-row-#{other.id}")
    refute has_element?(lv, "#app-row-#{deleted.id}")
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

  test "delete asks for confirmation and cancel keeps the app", %{conn: conn} do
    app = app_fixture()

    {:ok, lv, _html} = live(conn, "/admin/stream-service/apps")

    lv |> element("#delete-app-#{app.id}") |> render_click()

    assert has_element?(lv, "#delete-app-modal")
    assert has_element?(lv, "#delete-app-message", app.name)

    lv |> element("#cancel-delete-app") |> render_click()

    refute has_element?(lv, "#delete-app-modal")
    assert StreamService.get_app!(app.id).id == app.id
  end

  test "confirming delete removes the app and cascade-deletes its keys",
       %{conn: conn} do
    app = app_fixture()
    key = api_key_fixture(app)

    {:ok, lv, _html} = live(conn, "/admin/stream-service/apps")

    lv |> element("#delete-app-#{app.id}") |> render_click()
    lv |> element("#confirm-delete-app") |> render_click()

    refute has_element?(lv, "#app-row-#{app.id}")

    assert_raise Ecto.NoResultsError, fn -> StreamService.get_app!(app.id) end
    assert_raise Ecto.NoResultsError, fn -> StreamService.get_api_key!(key.id) end

    row = Repo.get(StreamServiceAppApiKey, key.id)
    assert row.deleted_at != nil
    assert row.api_key == nil
  end
end
