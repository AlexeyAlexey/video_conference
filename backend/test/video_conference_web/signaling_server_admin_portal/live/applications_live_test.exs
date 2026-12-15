defmodule VideoConferenceWeb.SignalingServerAdminPortal.ApplicationsLiveTest do
  use VideoConferenceWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import VideoConference.SignalingServerAdminPortalFixtures

  alias VideoConference.SignalingServerAdminPortal.Applications

  setup %{conn: conn} do
    admin = admin_fixture()
    %{conn: log_in_signaling_server_admin(conn, admin), admin: admin}
  end

  test "redirects unauthenticated visitors to the log-in page", %{conn: _conn} do
    conn = build_conn()

    assert {:error, {:redirect, %{to: "/signaling-server-admin/log-in"}}} =
             live(conn, "/signaling-server-admin/applications")
  end

  test "lists all applications with channel labels, enabled checkboxes, and actions",
       %{conn: conn} do
    application = application_fixture(%{"name" => "billing app"})
    disabled = application_fixture(%{"name" => "off app", "enabled" => "false"})

    {:ok, lv, _html} = live(conn, "/signaling-server-admin/applications")

    assert has_element?(lv, "#application-row-#{application.id}", "billing app")

    assert has_element?(
             lv,
             "#application-channel-#{application.id}",
             "Shared link conference"
           )

    assert has_element?(lv, "#enabled-application-#{application.id}[checked]")
    refute has_element?(lv, "#enabled-application-#{disabled.id}[checked]")
    assert has_element?(lv, "#rename-application-#{application.id}")
    assert has_element?(lv, "#edit-description-#{application.id}")
    refute has_element?(lv, "#delete-application-#{application.id}")
    refute has_element?(lv, "button", "Remove")
  end

  test "each row exposes the application's UUID with a copy control", %{conn: conn} do
    application = application_fixture(%{"name" => "billing app"})

    {:ok, lv, _html} = live(conn, "/signaling-server-admin/applications")

    assert has_element?(
             lv,
             "#app-id-value-#{application.id}.hidden",
             application.id
           )

    assert has_element?(lv, "#copy-app-id-#{application.id}[onclick*=clipboard]")
    assert has_element?(lv, "#application-row-#{application.id}", application.id)
  end

  test "each row has an actions menu with an API Keys item that navigates to that app's api keys page",
       %{conn: conn} do
    application = application_fixture()

    {:ok, lv, _html} = live(conn, "/signaling-server-admin/applications")

    assert has_element?(lv, "#application-actions-button-#{application.id}")
    assert has_element?(lv, "#application-actions-menu-#{application.id}")

    api_keys_path =
      "/signaling-server-admin/applications/api-keys?application_id=#{application.id}"

    assert {:error, {:live_redirect, %{to: ^api_keys_path}}} =
             lv |> element("#api-keys-application-#{application.id}") |> render_click()
  end

  test "sidebar links to applications", %{conn: conn} do
    {:ok, lv, _html} = live(conn, "/signaling-server-admin/applications")

    assert has_element?(
             lv,
             ~s|a#sidebar-applications-link[href="/signaling-server-admin/applications"]|
           )
  end

  test "adds an application picking a channel from the dropdown", %{conn: conn} do
    {:ok, lv, _html} = live(conn, "/signaling-server-admin/applications/new")

    lv |> element("#channel-name-dropdown-button") |> render_click()
    assert has_element?(lv, "#channel-name-dropdown button", "Shared link conference")
    assert has_element?(lv, "#channel-name-dropdown button", "Phone call")

    lv
    |> element(~s|#channel-name-dropdown button[phx-value-id="phone_call"]|)
    |> render_click()

    assert has_element?(
             lv,
             ~s|input[name="application[channel_name]"][value="phone_call"]|
           )

    lv
    |> form("#application-form",
      application: %{
        "name" => "new app",
        "description" => "created by test"
      }
    )
    |> render_submit()

    assert_patch(lv, "/signaling-server-admin/applications")
    assert render(lv) =~ "new app"

    application = Enum.find(Applications.list_applications(), &(&1.name == "new app"))
    assert application.description == "created by test"
    assert application.enabled == true
    assert application.channel_name == "phone_call"
    assert has_element?(lv, "#application-channel-#{application.id}", "Phone call")
  end

  test "adds an application with a name another application already has", %{conn: conn} do
    application = application_fixture(%{"name" => "taken"})
    {:ok, lv, _html} = live(conn, "/signaling-server-admin/applications/new")

    lv |> element("#channel-name-dropdown-button") |> render_click()

    lv
    |> element(~s|#channel-name-dropdown button[phx-value-id="shared_link_conference"]|)
    |> render_click()

    lv
    |> form("#application-form", application: %{"name" => "taken"})
    |> render_submit()

    assert_patch(lv, "/signaling-server-admin/applications")

    assert Enum.any?(
             Applications.list_applications(),
             &(&1.name == application.name and &1.id != application.id)
           )
  end

  test "shows an inline error on a blank name", %{conn: conn} do
    {:ok, lv, _html} = live(conn, "/signaling-server-admin/applications/new")

    lv |> element("#channel-name-dropdown-button") |> render_click()

    lv
    |> element(~s|#channel-name-dropdown button[phx-value-id="shared_link_conference"]|)
    |> render_click()

    lv
    |> form("#application-form", application: %{"name" => ""})
    |> render_submit()

    assert has_element?(lv, "#application-form p.text-error", "can't be blank")
  end

  test "shows an inline error when no channel is picked", %{conn: conn} do
    {:ok, lv, _html} = live(conn, "/signaling-server-admin/applications/new")

    lv
    |> form("#application-form", application: %{"name" => "channel-less"})
    |> render_submit()

    assert has_element?(lv, "#channel-name-field p.text-error", "can't be blank")
    assert Applications.list_applications() == []
  end

  test "renames an application through the name pencil modal", %{conn: conn} do
    application = application_fixture(%{"name" => "peer"})

    {:ok, lv, _html} = live(conn, "/signaling-server-admin/applications")

    lv |> element("#rename-application-#{application.id}") |> render_click()

    assert has_element?(lv, "#rename-application-modal")

    lv
    |> form("#rename-application-form", rename_application: %{"name" => "renamed"})
    |> render_submit()

    updated = Applications.get_application!(application.id)
    assert updated.name == "renamed"
    assert updated.description == application.description
    assert updated.enabled == application.enabled
    assert updated.channel_name == application.channel_name

    refute has_element?(lv, "#rename-application-modal")
    assert has_element?(lv, "#application-row-#{application.id}", "renamed")
  end

  test "edits an application's description through the description pencil modal",
       %{conn: conn} do
    application = application_fixture(%{"name" => "peer"})

    {:ok, lv, _html} = live(conn, "/signaling-server-admin/applications")

    lv |> element("#edit-description-#{application.id}") |> render_click()

    assert has_element?(lv, "#edit-description-modal")

    lv
    |> form("#edit-description-form",
      application_description: %{"description" => "updated desc"}
    )
    |> render_submit()

    updated = Applications.get_application!(application.id)
    assert updated.description == "updated desc"
    assert updated.name == application.name

    refute has_element?(lv, "#edit-description-modal")
    assert has_element?(lv, "#application-row-#{application.id}", "updated desc")
  end

  test "toggles an application's enabled flag via the checkbox", %{conn: conn} do
    application = application_fixture()

    {:ok, lv, _html} = live(conn, "/signaling-server-admin/applications")

    assert has_element?(lv, "#enabled-application-#{application.id}[checked]")

    lv |> element("#enabled-application-#{application.id}") |> render_click()

    assert Applications.get_application!(application.id).enabled == false
    refute has_element?(lv, "#enabled-application-#{application.id}[checked]")

    lv |> element("#enabled-application-#{application.id}") |> render_click()

    assert Applications.get_application!(application.id).enabled == true
    assert has_element?(lv, "#enabled-application-#{application.id}[checked]")
  end

  test "truncates descriptions longer than 50 characters with an expandable control",
       %{conn: conn} do
    long = String.duplicate("x", 60)
    application = application_fixture(%{"description" => long})
    short = application_fixture(%{"description" => "short desc"})

    {:ok, lv, _html} = live(conn, "/signaling-server-admin/applications")

    assert has_element?(
             lv,
             "#application-description-short-#{application.id}",
             String.slice(long, 0, 50) <> "..."
           )

    assert has_element?(lv, "#application-description-full-#{application.id}.hidden", long)
    assert has_element?(lv, "#application-description-#{application.id}[phx-click]")

    # short descriptions render as plain text without a toggle
    assert has_element?(lv, "#application-row-#{short.id} td", "short desc")
    refute has_element?(lv, "#application-description-#{short.id}")
  end

  test "paginates the applications list", %{conn: conn} do
    for n <- 1..21 do
      application_fixture(%{"name" => "app #{String.pad_leading(to_string(n), 2, "0")}"})
    end

    {:ok, lv, _html} = live(conn, "/signaling-server-admin/applications")

    assert has_element?(lv, "#page-status", "Page 1 of 2")
    assert has_element?(lv, "#applications-table tbody tr", "app 01")
    assert has_element?(lv, "#applications-table tbody tr", "app 20")
    refute has_element?(lv, "#applications-table tbody tr", "app 21")

    lv |> element("#next-page") |> render_click()

    assert_patch(lv, "/signaling-server-admin/applications?page=2")
    assert has_element?(lv, "#page-status", "Page 2 of 2")
    assert has_element?(lv, "#applications-table tbody tr", "app 21")
    refute has_element?(lv, "#applications-table tbody tr", "app 01")

    lv |> element("#prev-page") |> render_click()

    assert_patch(lv, "/signaling-server-admin/applications")
    assert has_element?(lv, "#page-status", "Page 1 of 2")
  end

  test "hides the pager when the list fits on one page", %{conn: conn} do
    application_fixture()

    {:ok, lv, _html} = live(conn, "/signaling-server-admin/applications")

    refute has_element?(lv, "#applications-pagination")
  end

  test "has no whole-row edit link or edit route", %{conn: conn} do
    application = application_fixture()

    {:ok, lv, _html} = live(conn, "/signaling-server-admin/applications")

    refute has_element?(lv, "#edit-application-#{application.id}")
    refute has_element?(lv, "a", "Edit")

    conn = get(conn, "/signaling-server-admin/applications/#{application.id}/edit")
    assert conn.status == 404
  end
end
