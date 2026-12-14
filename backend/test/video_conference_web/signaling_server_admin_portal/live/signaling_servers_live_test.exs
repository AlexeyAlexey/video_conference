defmodule VideoConferenceWeb.SignalingServerAdminPortal.SignalingServersLiveTest do
  use VideoConferenceWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import VideoConference.SignalingServerAdminPortalFixtures

  alias VideoConference.Countries
  alias VideoConference.SignalingServerAdminPortal.Applications.Application
  alias VideoConference.SignalingServerAdminPortal.Repo, as: PortalRepo
  alias VideoConference.SignalingServerAdminPortal.SignalingServers

  setup %{conn: conn} do
    admin = admin_fixture()
    %{conn: log_in_signaling_server_admin(conn, admin), admin: admin}
  end

  test "redirects unauthenticated visitors to the log-in page", %{conn: _conn} do
    conn = build_conn()

    assert {:error, {:redirect, %{to: "/signaling-server-admin/log-in"}}} =
             live(conn, "/signaling-server-admin/signaling-servers")
  end

  test "sidebar links to signaling servers", %{conn: conn} do
    {:ok, lv, _html} = live(conn, "/signaling-server-admin/signaling-servers")

    assert has_element?(
             lv,
             ~s|a#sidebar-signaling-servers-link[href="/signaling-server-admin/signaling-servers"]|
           )
  end

  test "lists all signaling servers with host, flag, description, applications, and actions",
       %{conn: conn} do
    application = application_fixture(%{"name" => "chipped app"})

    server =
      signaling_server_fixture(%{
        "name" => "edge-de",
        "host" => "10.0.0.1:443",
        "country" => "de",
        "description" => "edge node"
      })

    {:ok, _} = SignalingServers.assign_application(server.id, application.id)

    {:ok, lv, _html} = live(conn, "/signaling-server-admin/signaling-servers")

    assert has_element?(lv, "#signaling-server-row-#{server.id}", "edge-de")
    assert has_element?(lv, "#signaling-server-row-#{server.id}", "10.0.0.1:443")
    assert has_element?(lv, "#signaling-server-row-#{server.id}", Countries.flag("de"))
    assert has_element?(lv, "#signaling-server-row-#{server.id}", "edge node")

    assert has_element?(
             lv,
             "#application-chip-#{server.id}-#{application.id}",
             "chipped app"
           )

    assert has_element?(lv, "#rename-server-#{server.id}")
    assert has_element?(lv, "#edit-description-#{server.id}")
    assert has_element?(lv, "#edit-country-#{server.id}")
    assert has_element?(lv, "#server-actions-menu-#{server.id}")

    assert has_element?(
             lv,
             "#server-actions-menu-#{server.id} #assign-signaling-server-#{server.id}",
             "Assign applications"
           )

    assert has_element?(
             lv,
             "#server-actions-menu-#{server.id} #api-keys-signaling-server-#{server.id}",
             "API Keys"
           )

    refute has_element?(lv, "#delete-signaling-server-#{server.id}")
    refute has_element?(lv, "button", "Remove")
  end

  test "the assign menu item patches to that server's assign view", %{conn: conn} do
    server = signaling_server_fixture(%{"name" => "edge"})

    {:ok, lv, _html} = live(conn, "/signaling-server-admin/signaling-servers")

    lv |> element("#assign-signaling-server-#{server.id}") |> render_click()

    assert_patch(lv, "/signaling-server-admin/signaling-servers/#{server.id}/assign")
    assert has_element?(lv, "#assign-card", "Assign applications to edge")
  end

  test "the api keys menu item navigates to that server's api keys page", %{conn: conn} do
    server = signaling_server_fixture()

    {:ok, lv, _html} = live(conn, "/signaling-server-admin/signaling-servers")

    api_keys_path =
      "/signaling-server-admin/signaling-servers/api-keys?signaling_server_id=#{server.id}"

    assert {:error, {:live_redirect, %{to: ^api_keys_path}}} =
             lv |> element("#api-keys-signaling-server-#{server.id}") |> render_click()
  end

  test "shows each server's load as a read-only progress bar", %{conn: conn} do
    server = signaling_server_fixture()
    {:ok, _} = SignalingServers.update_signaling_server_load(server.id, 42)

    {:ok, lv, _html} = live(conn, "/signaling-server-admin/signaling-servers")

    assert has_element?(lv, "#signaling-servers-table th", "Load")

    assert has_element?(
             lv,
             ~s|progress#server-load-#{server.id}[value="42"][max="100"]|
           )

    assert has_element?(lv, "#server-load-pct-#{server.id}", "42%")

    # load is read-only: the column offers no edit control
    refute has_element?(lv, "#edit-load-#{server.id}")
    refute has_element?(lv, ~s|button[phx-click="edit-load"]|)
  end

  test "the description column truncates long descriptions with an expandable control",
       %{conn: conn} do
    long = String.duplicate("x", 60)
    server = signaling_server_fixture(%{"description" => long})
    short = signaling_server_fixture(%{"description" => "short desc"})

    {:ok, lv, _html} = live(conn, "/signaling-server-admin/signaling-servers")

    assert has_element?(
             lv,
             "#server-description-short-#{server.id}",
             String.slice(long, 0, 50) <> "..."
           )

    assert has_element?(lv, "#server-description-full-#{server.id}.hidden", long)
    assert has_element?(lv, "#server-description-#{server.id}[phx-click]")

    # description content wraps inside its column instead of overlapping
    assert has_element?(
             lv,
             "#server-description-full-#{server.id}.break-all.whitespace-pre-wrap"
           )

    assert has_element?(lv, "#server-description-short-#{server.id}.break-all")
    refute render(lv) =~ long <> "..."

    # short descriptions render as plain text without a toggle
    assert has_element?(lv, "#signaling-server-row-#{short.id} td", "short desc")
    refute has_element?(lv, "#server-description-#{short.id}")
  end

  test "filters signaling servers by application", %{conn: conn} do
    application = application_fixture()
    assigned = signaling_server_fixture(%{"name" => "assigned"})
    _other = signaling_server_fixture(%{"name" => "other"})
    {:ok, _} = SignalingServers.assign_application(assigned.id, application.id)

    {:ok, lv, _html} = live(conn, "/signaling-server-admin/signaling-servers")

    lv |> element("#application-filter-dropdown-button") |> render_click()

    lv
    |> element(~s|#application-filter-dropdown button[phx-value-id="#{application.id}"]|)
    |> render_click()

    assert_patch(
      lv,
      "/signaling-server-admin/signaling-servers?application_id=#{application.id}"
    )

    assert has_element?(lv, "#signaling-server-row-#{assigned.id}")
    refute has_element?(lv, "tr[id^=signaling-server-row-]", "other")
  end

  test "filters to unassigned signaling servers", %{conn: conn} do
    application = application_fixture()
    assigned = signaling_server_fixture(%{"name" => "assigned"})
    unassigned = signaling_server_fixture(%{"name" => "unassigned"})
    {:ok, _} = SignalingServers.assign_application(assigned.id, application.id)

    {:ok, lv, _html} = live(conn, "/signaling-server-admin/signaling-servers")

    lv |> element("#application-filter-dropdown-button") |> render_click()

    lv
    |> element(~s|#application-filter-dropdown button[phx-value-id="unassigned"]|)
    |> render_click()

    assert_patch(lv, "/signaling-server-admin/signaling-servers?application_id=unassigned")
    assert has_element?(lv, "#signaling-server-row-#{unassigned.id}")
    refute has_element?(lv, "#signaling-server-row-#{assigned.id}")
  end

  test "filter options are searchable", %{conn: conn} do
    application = application_fixture(%{"name" => "zucchini app"})
    _other = application_fixture(%{"name" => "apple app"})

    {:ok, lv, _html} = live(conn, "/signaling-server-admin/signaling-servers")

    lv |> element("#application-filter-dropdown-button") |> render_click()

    assert has_element?(
             lv,
             ~s|#application-filter-dropdown button[phx-value-id="#{application.id}"]|
           )

    lv
    |> element("#application-filter-search")
    |> render_change(%{"application-filter_search" => "zucch"})

    assert has_element?(
             lv,
             ~s|#application-filter-dropdown button[phx-value-id="#{application.id}"]|
           )

    refute has_element?(lv, "#application-filter-dropdown button", "apple app")
  end

  test "clearing the filter lists every server again", %{conn: conn} do
    application = application_fixture()
    assigned = signaling_server_fixture(%{"name" => "assigned"})
    unassigned = signaling_server_fixture(%{"name" => "unassigned"})
    {:ok, _} = SignalingServers.assign_application(assigned.id, application.id)

    {:ok, lv, _html} =
      live(conn, "/signaling-server-admin/signaling-servers?application_id=unassigned")

    refute has_element?(lv, "#signaling-server-row-#{assigned.id}")

    lv |> element("#application-filter-dropdown-button") |> render_click()
    lv |> element("#application-filter-option-none") |> render_click()

    assert_patch(lv, "/signaling-server-admin/signaling-servers")
    assert has_element?(lv, "#signaling-server-row-#{assigned.id}")
    assert has_element?(lv, "#signaling-server-row-#{unassigned.id}")
  end

  test "adds a signaling server", %{conn: conn} do
    {:ok, lv, _html} = live(conn, "/signaling-server-admin/signaling-servers/new")

    lv |> element("#country-dropdown-button") |> render_click()

    lv
    |> element(~s|#country-dropdown button[phx-value-code="jp"]|)
    |> render_click()

    lv
    |> form("#signaling-server-form",
      signaling_server: %{
        "name" => "new server",
        "host" => "203.0.113.10"
      }
    )
    |> render_submit()

    assert_patch(lv, "/signaling-server-admin/signaling-servers")
    assert render(lv) =~ "new server"

    server =
      Enum.find(SignalingServers.list_signaling_servers(), &(&1.name == "new server"))

    assert server.host == "203.0.113.10"
    assert server.country == "jp"
    assert server.settings == %{}
  end

  test "shows an inline error on a blank name", %{conn: conn} do
    {:ok, lv, _html} = live(conn, "/signaling-server-admin/signaling-servers/new")

    lv
    |> form("#signaling-server-form", signaling_server: %{"name" => ""})
    |> render_submit()

    assert has_element?(lv, "#signaling-server-form p.text-error", "can't be blank")
  end

  test "shows an inline error on a blank host", %{conn: conn} do
    {:ok, lv, _html} = live(conn, "/signaling-server-admin/signaling-servers/new")

    lv
    |> form("#signaling-server-form",
      signaling_server: %{"name" => "no host", "host" => ""}
    )
    |> render_submit()

    assert has_element?(lv, "#signaling-server-form p.text-error", "can't be blank")
    refute has_element?(lv, "tr[id^=signaling-server-row-]", "no host")

    assert Enum.find(SignalingServers.list_signaling_servers(), &(&1.name == "no host")) ==
             nil
  end

  test "adds a signaling server with a name another server already has", %{conn: conn} do
    _server = signaling_server_fixture(%{"name" => "taken"})
    {:ok, lv, _html} = live(conn, "/signaling-server-admin/signaling-servers/new")

    lv
    |> form("#signaling-server-form",
      signaling_server: %{"name" => "taken", "host" => "203.0.113.20"}
    )
    |> render_submit()

    assert_patch(lv, "/signaling-server-admin/signaling-servers")

    assert Enum.count(SignalingServers.list_signaling_servers(), &(&1.name == "taken")) == 2
  end

  test "shows an inline error on a duplicate host", %{conn: conn} do
    _server = signaling_server_fixture(%{"host" => "10.0.0.1:443"})
    {:ok, lv, _html} = live(conn, "/signaling-server-admin/signaling-servers/new")

    lv
    |> form("#signaling-server-form",
      signaling_server: %{"name" => "new", "host" => "10.0.0.1:443"}
    )
    |> render_submit()

    assert has_element?(lv, "#signaling-server-form p.text-error", "has already been taken")
  end

  test "renames a server through the name pencil modal", %{conn: conn} do
    server = signaling_server_fixture(%{"name" => "edge-1", "host" => "1.1.1.1"})

    {:ok, lv, _html} = live(conn, "/signaling-server-admin/signaling-servers")

    lv |> element("#rename-server-#{server.id}") |> render_click()

    assert has_element?(lv, "#rename-server-modal")

    lv
    |> form("#rename-server-form", rename_server: %{"name" => "edge-renamed"})
    |> render_submit()

    updated = SignalingServers.get_signaling_server!(server.id)
    assert updated.name == "edge-renamed"
    assert updated.host == "1.1.1.1"

    refute has_element?(lv, "#rename-server-modal")
    assert has_element?(lv, "#signaling-server-row-#{server.id}", "edge-renamed")
  end

  test "renames a server to a name another server already has", %{conn: conn} do
    _other = signaling_server_fixture(%{"name" => "taken"})
    server = signaling_server_fixture(%{"name" => "edge-1"})

    {:ok, lv, _html} = live(conn, "/signaling-server-admin/signaling-servers")

    lv |> element("#rename-server-#{server.id}") |> render_click()

    lv
    |> form("#rename-server-form", rename_server: %{"name" => "taken"})
    |> render_submit()

    refute has_element?(lv, "#rename-server-modal")
    assert SignalingServers.get_signaling_server!(server.id).name == "taken"
  end

  test "edits a server's description through the description pencil modal", %{conn: conn} do
    server = signaling_server_fixture(%{"name" => "edge"})

    {:ok, lv, _html} = live(conn, "/signaling-server-admin/signaling-servers")

    lv |> element("#edit-description-#{server.id}") |> render_click()

    assert has_element?(lv, "#edit-description-modal")

    lv
    |> form("#edit-description-form",
      server_description: %{"description" => "new desc"}
    )
    |> render_submit()

    assert SignalingServers.get_signaling_server!(server.id).description == "new desc"

    refute has_element?(lv, "#edit-description-modal")
    assert has_element?(lv, "#signaling-server-row-#{server.id}", "new desc")
  end

  test "edits a server's country through the country pencil modal", %{conn: conn} do
    server = signaling_server_fixture(%{"name" => "edge", "country" => "de"})

    {:ok, lv, _html} = live(conn, "/signaling-server-admin/signaling-servers")

    lv |> element("#edit-country-#{server.id}") |> render_click()

    assert has_element?(lv, "#edit-country-modal")
    assert has_element?(lv, "#edit-country-dropdown-button")

    lv |> element("#edit-country-dropdown-button") |> render_click()

    # the dropdown is searchable to simplify finding the country
    assert has_element?(lv, "#edit-country-search")

    lv
    |> element("#edit-country-search")
    |> render_change(%{"edit-country_search" => "japan"})

    refute has_element?(lv, "#edit-country-dropdown button", Countries.flag("de"))

    lv
    |> element(~s|#edit-country-dropdown button[phx-value-code="jp"]|)
    |> render_click()

    assert has_element?(lv, ~s|input[name="edit_country[country]"][value="jp"]|)

    lv |> form("#edit-country-form") |> render_submit()

    assert SignalingServers.get_signaling_server!(server.id).country == "jp"

    refute has_element?(lv, "#edit-country-modal")
    assert has_element?(lv, "#signaling-server-row-#{server.id}", Countries.flag("jp"))
  end

  test "the country modal's empty choice clears the country", %{conn: conn} do
    server = signaling_server_fixture(%{"name" => "edge", "country" => "de"})

    {:ok, lv, _html} = live(conn, "/signaling-server-admin/signaling-servers")

    lv |> element("#edit-country-#{server.id}") |> render_click()
    lv |> element("#edit-country-dropdown-button") |> render_click()
    lv |> element("#edit-country-option-none") |> render_click()

    assert has_element?(lv, ~s|input[name="edit_country[country]"][value=""]|)

    lv |> form("#edit-country-form") |> render_submit()

    assert SignalingServers.get_signaling_server!(server.id).country == nil
    refute has_element?(lv, "#edit-country-modal")
  end

  test "host has no edit affordance and no whole-row edit control", %{conn: conn} do
    server = signaling_server_fixture(%{"host" => "1.1.1.1"})

    {:ok, lv, _html} = live(conn, "/signaling-server-admin/signaling-servers")

    # the host cell renders plain text with no buttons
    refute has_element?(lv, "#signaling-server-row-#{server.id} td:nth-child(2) button")
    refute has_element?(lv, "#edit-signaling-server-#{server.id}")

    # editing every editable field leaves the stored host unchanged
    lv |> element("#rename-server-#{server.id}") |> render_click()

    lv
    |> form("#rename-server-form", rename_server: %{"name" => "x"})
    |> render_submit()

    lv |> element("#edit-description-#{server.id}") |> render_click()

    lv
    |> form("#edit-description-form", server_description: %{"description" => "y"})
    |> render_submit()

    lv |> element("#edit-country-#{server.id}") |> render_click()
    lv |> element("#edit-country-dropdown-button") |> render_click()

    lv
    |> element(~s|#edit-country-dropdown button[phx-value-code="jp"]|)
    |> render_click()

    lv |> form("#edit-country-form") |> render_submit()

    assert SignalingServers.get_signaling_server!(server.id).host == "1.1.1.1"
  end

  test "the edit route is gone", %{conn: conn} do
    server = signaling_server_fixture()

    conn = get(conn, "/signaling-server-admin/signaling-servers/#{server.id}/edit")

    assert conn.status == 404
  end

  test "assign view toggles application checkboxes immediately", %{conn: conn} do
    app1 = application_fixture(%{"name" => "app one"})
    app2 = application_fixture(%{"name" => "app two"})
    server = signaling_server_fixture(%{"name" => "edge"})
    {:ok, _} = SignalingServers.assign_application(server.id, app1.id)

    {:ok, lv, _html} =
      live(conn, "/signaling-server-admin/signaling-servers/#{server.id}/assign")

    assert render(lv) =~ "Assign applications to edge"
    assert has_element?(lv, "#assign-application-#{app1.id}[checked]")
    refute has_element?(lv, "#assign-application-#{app2.id}[checked]")

    # unchecking an assigned application removes the assignment at once
    lv |> element("#assign-application-#{app1.id}") |> render_click()

    assert SignalingServers.get_signaling_server!(server.id).applications == []
    refute has_element?(lv, "#assign-application-#{app1.id}[checked]")

    # checking an application assigns it at once
    lv |> element("#assign-application-#{app2.id}") |> render_click()

    assert Enum.map(SignalingServers.get_signaling_server!(server.id).applications, & &1.id) ==
             [app2.id]

    assert has_element?(lv, "#assign-application-#{app2.id}[checked]")
  end

  test "assign view back link returns to the list", %{conn: conn} do
    server = signaling_server_fixture()

    {:ok, lv, _html} =
      live(conn, "/signaling-server-admin/signaling-servers/#{server.id}/assign")

    lv |> element("#back-to-signaling-servers") |> render_click()

    assert_patch(lv, "/signaling-server-admin/signaling-servers")
  end

  test "assign view shows a back link and a notice when there are no applications",
       %{conn: conn} do
    PortalRepo.delete_all(Application)
    server = signaling_server_fixture()

    {:ok, lv, _html} =
      live(conn, "/signaling-server-admin/signaling-servers/#{server.id}/assign")

    assert has_element?(lv, "#no-applications-to-assign", "No applications yet")
    assert has_element?(lv, "#back-to-signaling-servers")
  end
end
