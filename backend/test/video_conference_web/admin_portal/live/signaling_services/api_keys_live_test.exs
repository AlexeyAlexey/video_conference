defmodule VideoConferenceWeb.AdminPortal.SignalingServices.ApiKeysLiveTest do
  use VideoConferenceWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import VideoConference.AdminPortalFixtures
  import VideoConference.SignalingServicesFixtures

  alias VideoConference.AdminPortal.SignalingServices
  alias VideoConference.AdminPortal.SignalingServices.SignalingServiceAppApiKey
  alias VideoConference.Repo

  setup %{conn: conn} do
    admin = admin_fixture()
    %{conn: log_in_admin(conn, admin), admin: admin}
  end

  test "redirects unauthenticated visitors to the log-in page", %{conn: _conn} do
    conn = build_conn()

    assert {:error, {:redirect, %{to: "/admin/log-in"}}} =
             live(conn, "/admin/signaling-service/apps/api-keys")
  end

  test "links to signaling service API keys from the sidebar", %{conn: conn} do
    {:ok, lv, _html} = live(conn, "/admin/signaling-service/apps/api-keys")

    assert has_element?(
             lv,
             ~s|a#sidebar-signaling-service-api-keys-link[href="/admin/signaling-service/apps/api-keys"]|
           )
  end

  test "prompts to select an app before listing keys or adding one", %{conn: conn} do
    _app = app_fixture()

    {:ok, lv, _html} = live(conn, "/admin/signaling-service/apps/api-keys")

    assert has_element?(lv, "#select-app-prompt")
    refute has_element?(lv, "#api-keys-table")
    refute has_element?(lv, "#add-api-key")
  end

  test "filter options are app names and picking one lists that app's keys",
       %{conn: conn} do
    app = app_fixture(%{"name" => "prod app"})
    other = app_fixture(%{"name" => "staging app"})
    app_fixture(%{"name" => "old app"})

    key = api_key_fixture(app, %{"name" => "key-one"})
    other_key = api_key_fixture(other)

    {:ok, lv, _html} = live(conn, "/admin/signaling-service/apps/api-keys")

    lv |> element("#app-filter-dropdown-button") |> render_click()

    assert has_element?(
             lv,
             ~s|#app-filter-dropdown button[phx-value-id="#{app.id}"]|,
             "prod app"
           )

    refute has_element?(lv, "#app-filter-option-none")
    assert has_element?(lv, "#app-filter-dropdown button", "old app")

    lv
    |> element(~s|#app-filter-dropdown button[phx-value-id="#{app.id}"]|)
    |> render_click()

    assert_patch(lv, "/admin/signaling-service/apps/api-keys?app_id=#{app.id}")

    assert has_element?(lv, "#api-key-row-#{key.id}")
    refute has_element?(lv, "#api-key-row-#{other_key.id}")
    refute has_element?(lv, "#select-app-prompt")
  end

  test "filter options are searchable", %{conn: conn} do
    app = app_fixture(%{"name" => "zucchini"})
    _other = app_fixture(%{"name" => "apple"})

    {:ok, lv, _html} = live(conn, "/admin/signaling-service/apps/api-keys")

    lv |> element("#app-filter-dropdown-button") |> render_click()

    lv
    |> element("#app-filter-search")
    |> render_change(%{"app-filter_search" => "zucch"})

    assert has_element?(
             lv,
             ~s|#app-filter-dropdown button[phx-value-id="#{app.id}"]|
           )

    refute has_element?(lv, "#app-filter-dropdown button", "apple")
  end

  test "opening the page with an app_id param lists that app's keys", %{conn: conn} do
    app = app_fixture()
    key = api_key_fixture(app)

    {:ok, lv, _html} =
      live(conn, "/admin/signaling-service/apps/api-keys?app_id=#{app.id}")

    assert has_element?(lv, "#api-key-row-#{key.id}")
    refute has_element?(lv, "#select-app-prompt")
  end

  test "shows an empty state when the app has no keys", %{conn: conn} do
    app = app_fixture()

    {:ok, lv, _html} =
      live(conn, "/admin/signaling-service/apps/api-keys?app_id=#{app.id}")

    assert has_element?(lv, "#no-api-keys")
    refute has_element?(lv, "#api-keys-table")
  end

  test "adds an API key through the modal storing only ciphertext", %{conn: conn} do
    app = app_fixture(%{"name" => "prod app"})

    {:ok, lv, _html} =
      live(conn, "/admin/signaling-service/apps/api-keys?app_id=#{app.id}")

    lv |> element("#add-api-key") |> render_click()

    assert has_element?(lv, "#add-api-key-modal")
    assert has_element?(lv, "#add-api-key-app", "prod app")

    lv
    |> form("#api-key-form",
      api_key: %{"name" => "prod", "api_key" => "saak_pasted_secret"}
    )
    |> render_submit()

    refute has_element?(lv, "#add-api-key-modal")

    [key] = SignalingServices.list_api_keys(app.id)
    assert key.name == "prod"
    assert key.api_key != "saak_pasted_secret"
    assert {:ok, "saak_pasted_secret"} = SignalingServices.decrypt_api_key(key)

    html = render(lv)
    refute html =~ "saak_pasted_secret"
    assert has_element?(lv, "#api-key-row-#{key.id}")
  end

  test "toggles a key's enabled flag", %{conn: conn} do
    app = app_fixture()
    key = api_key_fixture(app, %{"enabled" => true})

    {:ok, lv, _html} =
      live(conn, "/admin/signaling-service/apps/api-keys?app_id=#{app.id}")

    lv |> element("#enabled-key-#{key.id}") |> render_click()

    assert SignalingServices.get_api_key!(key.id).enabled == false
  end

  test "enabling a second key shows an error", %{conn: conn} do
    app = app_fixture()
    _enabled = api_key_fixture(app, %{"enabled" => true})
    disabled = api_key_fixture(app, %{"enabled" => false})

    {:ok, lv, _html} =
      live(conn, "/admin/signaling-service/apps/api-keys?app_id=#{app.id}")

    lv |> element("#enabled-key-#{disabled.id}") |> render_click()

    assert render(lv) =~ "only one enabled API key per app is allowed"
    assert SignalingServices.get_api_key!(disabled.id).enabled == false
  end

  test "adding a second enabled key shows an inline error", %{conn: conn} do
    app = app_fixture()
    _enabled = api_key_fixture(app, %{"enabled" => true})

    {:ok, lv, _html} =
      live(conn, "/admin/signaling-service/apps/api-keys?app_id=#{app.id}")

    lv |> element("#add-api-key") |> render_click()

    html =
      lv
      |> form("#api-key-form",
        api_key: %{"name" => "second", "api_key" => "saak_second", "enabled" => "true"}
      )
      |> render_submit()

    assert html =~ "only one enabled API key per app is allowed"
    assert has_element?(lv, "#add-api-key-modal")
  end

  test "renames a key through the modal", %{conn: conn} do
    app = app_fixture()
    key = api_key_fixture(app, %{"name" => "old name"})

    {:ok, lv, _html} =
      live(conn, "/admin/signaling-service/apps/api-keys?app_id=#{app.id}")

    lv |> element("#rename-key-#{key.id}") |> render_click()

    assert has_element?(lv, "#rename-key-modal")

    lv
    |> form("#rename-key-form", rename_key: %{"name" => "new name"})
    |> render_submit()

    refute has_element?(lv, "#rename-key-modal")
    assert SignalingServices.get_api_key!(key.id).name == "new name"
  end

  test "delete asks for confirmation and confirm wipes the secret", %{conn: conn} do
    app = app_fixture()
    key = api_key_fixture(app, %{"name" => "prod key"})

    {:ok, lv, _html} =
      live(conn, "/admin/signaling-service/apps/api-keys?app_id=#{app.id}")

    lv |> element("#delete-key-#{key.id}") |> render_click()

    assert has_element?(lv, "#delete-key-modal")
    assert has_element?(lv, "#delete-key-message", "prod key")

    lv |> element("#confirm-delete-key") |> render_click()

    refute has_element?(lv, "#api-key-row-#{key.id}")

    assert_raise Ecto.NoResultsError, fn -> SignalingServices.get_api_key!(key.id) end

    row = Repo.get(SignalingServiceAppApiKey, key.id)
    assert row.deleted_at != nil
    assert row.api_key == nil
  end
end
