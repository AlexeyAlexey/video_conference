defmodule VideoConferenceWeb.StreamServerAdminPortal.StreamServerPublicKeysLiveTest do
  use VideoConferenceWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import VideoConference.StreamServerAdminPortalFixtures

  alias VideoConference.StreamServerAdminPortal.Applications
  alias VideoConference.StreamServerAdminPortal.Applications.StreamServerPublicKey

  setup %{conn: conn} do
    admin = admin_fixture()
    %{conn: log_in_stream_server_admin(conn, admin), admin: admin}
  end

  test "redirects unauthenticated visitors to the log-in page", %{conn: _conn} do
    conn = build_conn()

    assert {:error, {:redirect, %{to: "/stream-server-admin/log-in"}}} =
             live(conn, "/stream-server-admin/applications/stream-server-public-keys")
  end

  test "links to stream server public keys from the sidebar under applications", %{conn: conn} do
    {:ok, lv, _html} = live(conn, "/stream-server-admin/applications/stream-server-public-keys")

    assert has_element?(
             lv,
             ~s|a#sidebar-stream-server-public-keys-link[href="/stream-server-admin/applications/stream-server-public-keys"]|
           )
  end

  test "prompts to select an application before listing keys or adding one",
       %{conn: conn} do
    application = application_fixture()
    key = stream_server_public_key_fixture(application)

    {:ok, lv, _html} = live(conn, "/stream-server-admin/applications/stream-server-public-keys")

    assert has_element?(lv, "#select-application-prompt")
    refute has_element?(lv, "#public-keys-table")
    refute has_element?(lv, "#key-row-#{key.id}")
    refute has_element?(lv, "#add-key")
  end

  test "selection options are application names and picking one lists that app's keys",
       %{conn: conn} do
    application = application_fixture(%{"name" => "billing app"})
    other = application_fixture(%{"name" => "metrics app"})
    key = stream_server_public_key_fixture(application, %{"name" => "key-one"})
    other_key = stream_server_public_key_fixture(other)

    {:ok, lv, _html} = live(conn, "/stream-server-admin/applications/stream-server-public-keys")

    lv |> element("#application-filter-dropdown-button") |> render_click()

    assert has_element?(
             lv,
             ~s|#application-filter-dropdown button[phx-value-id="#{application.id}"]|,
             "billing app"
           )

    refute has_element?(lv, "#application-filter-option-none")

    lv
    |> element(~s|#application-filter-dropdown button[phx-value-id="#{application.id}"]|)
    |> render_click()

    assert_patch(
      lv,
      "/stream-server-admin/applications/stream-server-public-keys?application_id=#{application.id}"
    )

    assert has_element?(lv, "#key-row-#{key.id}")
    refute has_element?(lv, "#key-row-#{other_key.id}")
    refute has_element?(lv, "#select-application-prompt")
  end

  test "selection options are searchable", %{conn: conn} do
    application = application_fixture(%{"name" => "zucchini app"})
    _other = application_fixture(%{"name" => "apple app"})

    {:ok, lv, _html} = live(conn, "/stream-server-admin/applications/stream-server-public-keys")

    lv |> element("#application-filter-dropdown-button") |> render_click()

    lv
    |> element("#application-filter-search")
    |> render_change(%{"application-filter_search" => "zucch"})

    assert has_element?(
             lv,
             ~s|#application-filter-dropdown button[phx-value-id="#{application.id}"]|
           )

    refute has_element?(lv, "#application-filter-dropdown button", "apple app")
  end

  test "opening the page with an application_id param lists that app's keys",
       %{conn: conn} do
    application = application_fixture()
    key = stream_server_public_key_fixture(application)

    {:ok, lv, _html} =
      live(
        conn,
        "/stream-server-admin/applications/stream-server-public-keys?application_id=#{application.id}"
      )

    assert has_element?(lv, "#key-row-#{key.id}")
    refute has_element?(lv, "#select-application-prompt")
  end

  test "shows 'No stream server public keys yet' for an application without keys",
       %{conn: conn} do
    application = application_fixture()
    _other_key = stream_server_public_key_fixture(application_fixture())

    {:ok, lv, _html} =
      live(
        conn,
        "/stream-server-admin/applications/stream-server-public-keys?application_id=#{application.id}"
      )

    assert has_element?(lv, "#no-public-keys", "No stream server public keys yet")
    refute has_element?(lv, "#public-keys-table")
  end

  test "adds a stream server public key for the selected application through the modal",
       %{conn: conn} do
    application = application_fixture(%{"name" => "billing app"})

    {:ok, lv, _html} =
      live(
        conn,
        "/stream-server-admin/applications/stream-server-public-keys?application_id=#{application.id}"
      )

    lv |> element("#add-key") |> render_click()

    assert has_element?(lv, "#add-key-modal")
    assert has_element?(lv, "#add-key-application", "billing app")
    refute has_element?(lv, "input[name='stream_server_public_key[application_id]']")

    lv
    |> form("#key-form",
      stream_server_public_key: %{
        "name" => "new key",
        "key" => valid_public_key_pem(),
        "description" => "added by test"
      }
    )
    |> render_submit()

    [loaded] = Applications.list_stream_server_public_keys(application.id)
    assert loaded.name == "new key"
    assert loaded.key == valid_public_key_pem()
    assert loaded.description == "added by test"
    assert loaded.enabled == true
    assert has_element?(lv, "#key-row-#{loaded.id} td", loaded.id)
  end

  test "picking an algorithm in the add modal updates the dropdown label",
       %{conn: conn} do
    application = application_fixture()

    {:ok, lv, _html} =
      live(
        conn,
        "/stream-server-admin/applications/stream-server-public-keys?application_id=#{application.id}"
      )

    lv |> element("#add-key") |> render_click()

    assert has_element?(lv, "#algorithm-dropdown-button", "RS256")

    lv |> element("#algorithm-dropdown-button") |> render_click()
    lv |> element("#algorithm-option-EdDSA") |> render_click()

    assert has_element?(lv, "#algorithm-dropdown-button", "EdDSA")

    lv
    |> form("#key-form", stream_server_public_key: %{"name" => "typed name"})
    |> render_change()

    assert has_element?(lv, "#algorithm-dropdown-button", "EdDSA")
  end

  test "shows an inline error when the public key is missing", %{conn: conn} do
    application = application_fixture()

    {:ok, lv, _html} =
      live(
        conn,
        "/stream-server-admin/applications/stream-server-public-keys?application_id=#{application.id}"
      )

    lv |> element("#add-key") |> render_click()

    html =
      lv
      |> form("#key-form", stream_server_public_key: %{"name" => "x"})
      |> render_submit()

    assert html =~ "can&#39;t be blank" or html =~ "can't be blank"
    assert has_element?(lv, "#add-key-modal")
    assert Applications.list_stream_server_public_keys(application.id) == []
  end

  test "the add form has no private key field and the page has no generate flow",
       %{conn: conn} do
    application = application_fixture()

    {:ok, lv, _html} =
      live(
        conn,
        "/stream-server-admin/applications/stream-server-public-keys?application_id=#{application.id}"
      )

    lv |> element("#add-key") |> render_click()

    refute render(lv) =~ "private_key"
    refute has_element?(lv, "#generate-key-link")
    refute has_element?(lv, "a", "Generate")
  end

  test "the key id column shows the key record's UUID with a copy control",
       %{conn: conn} do
    application = application_fixture()
    key = stream_server_public_key_fixture(application)

    {:ok, lv, _html} =
      live(
        conn,
        "/stream-server-admin/applications/stream-server-public-keys?application_id=#{application.id}"
      )

    assert has_element?(lv, "#key-row-#{key.id} td", key.id)
    assert {:ok, _} = Ecto.UUID.cast(key.id)
    assert has_element?(lv, "#key-id-value-#{key.id}.hidden", key.id)

    assert has_element?(
             lv,
             ~s|#copy-key-id-#{key.id}[onclick*="navigator.clipboard.writeText"]|
           )
  end

  test "the public key column shows a show control instead of the key content",
       %{conn: conn} do
    application = application_fixture()
    key = stream_server_public_key_fixture(application)

    {:ok, lv, html} =
      live(
        conn,
        "/stream-server-admin/applications/stream-server-public-keys?application_id=#{application.id}"
      )

    refute html =~ valid_public_key_pem()
    assert has_element?(lv, "#key-row-#{key.id} #show-key-#{key.id}")
  end

  test "shows the full public key in a modal with a copy control", %{conn: conn} do
    application = application_fixture()
    key = stream_server_public_key_fixture(application)

    {:ok, lv, _html} =
      live(
        conn,
        "/stream-server-admin/applications/stream-server-public-keys?application_id=#{application.id}"
      )

    refute has_element?(lv, "#show-key-modal")

    lv |> element("#show-key-#{key.id}") |> render_click()

    assert has_element?(lv, "#show-key-modal")
    assert has_element?(lv, "#show-key-content")
    assert render(lv) =~ key.key

    assert has_element?(
             lv,
             ~s|#copy-public-key[onclick*="navigator.clipboard.writeText"]|
           )
  end

  test "renames a key through the name pencil modal without touching the key",
       %{conn: conn} do
    application = application_fixture()
    key = stream_server_public_key_fixture(application)

    {:ok, lv, _html} =
      live(
        conn,
        "/stream-server-admin/applications/stream-server-public-keys?application_id=#{application.id}"
      )

    lv |> element("#rename-key-#{key.id}") |> render_click()

    assert has_element?(lv, "#rename-key-modal")

    lv
    |> form("#rename-key-form", rename_key: %{"name" => "renamed key"})
    |> render_submit()

    updated = Applications.get_stream_server_public_key!(key.id)
    assert updated.name == "renamed key"
    assert updated.key == key.key

    refute has_element?(lv, "#rename-key-modal")
    assert has_element?(lv, "#key-row-#{key.id}", "renamed key")
  end

  test "edits a key's description through the description pencil modal", %{conn: conn} do
    application = application_fixture()
    key = stream_server_public_key_fixture(application)

    {:ok, lv, _html} =
      live(
        conn,
        "/stream-server-admin/applications/stream-server-public-keys?application_id=#{application.id}"
      )

    lv |> element("#edit-description-#{key.id}") |> render_click()

    assert has_element?(lv, "#edit-description-modal")

    lv
    |> form("#edit-description-form", key_description: %{"description" => "new desc"})
    |> render_submit()

    updated = Applications.get_stream_server_public_key!(key.id)
    assert updated.description == "new desc"

    refute has_element?(lv, "#edit-description-modal")
    assert has_element?(lv, "#key-row-#{key.id}", "new desc")
  end

  test "truncates descriptions longer than 50 characters with an expandable control",
       %{conn: conn} do
    application = application_fixture()
    long = String.duplicate("x", 60)
    key = stream_server_public_key_fixture(application, %{"description" => long})
    short = stream_server_public_key_fixture(application, %{"description" => "short desc"})

    {:ok, lv, _html} =
      live(
        conn,
        "/stream-server-admin/applications/stream-server-public-keys?application_id=#{application.id}"
      )

    assert has_element?(
             lv,
             "#key-description-short-#{key.id}",
             String.slice(long, 0, 50) <> "..."
           )

    assert has_element?(lv, "#key-description-full-#{key.id}.hidden", long)
    assert has_element?(lv, "#key-description-#{key.id}[phx-click]")

    # description content wraps inside its column instead of overlapping
    assert has_element?(lv, "#key-description-full-#{key.id}.break-all.whitespace-pre-wrap")
    assert has_element?(lv, "#key-description-short-#{key.id}.break-all")
    refute render(lv) =~ long <> "..."

    # short descriptions render as plain text without a toggle
    assert has_element?(lv, "#key-row-#{short.id} td", "short desc")
    refute has_element?(lv, "#key-description-#{short.id}")
  end

  test "toggles a key's enabled flag via the checkbox", %{conn: conn} do
    application = application_fixture()
    key = stream_server_public_key_fixture(application)

    {:ok, lv, _html} =
      live(
        conn,
        "/stream-server-admin/applications/stream-server-public-keys?application_id=#{application.id}"
      )

    assert has_element?(lv, "#enabled-key-#{key.id}[checked]")

    lv |> element("#enabled-key-#{key.id}") |> render_click()

    assert Applications.get_stream_server_public_key!(key.id).enabled == false
    refute has_element?(lv, "#enabled-key-#{key.id}[checked]")

    lv |> element("#enabled-key-#{key.id}") |> render_click()

    assert Applications.get_stream_server_public_key!(key.id).enabled == true
    assert has_element?(lv, "#enabled-key-#{key.id}[checked]")
  end

  test "the row actions menu offers only Remove", %{conn: conn} do
    application = application_fixture()
    key = stream_server_public_key_fixture(application)

    {:ok, lv, _html} =
      live(
        conn,
        "/stream-server-admin/applications/stream-server-public-keys?application_id=#{application.id}"
      )

    assert has_element?(lv, "#key-actions-#{key.id}")
    assert has_element?(lv, "#key-actions-#{key.id} #delete-key-#{key.id}", "Remove")
    refute has_element?(lv, "#change-app-#{key.id}")
  end

  test "the add modal offers the supported algorithms with RS256 preselected",
       %{conn: conn} do
    application = application_fixture()

    {:ok, lv, _html} =
      live(
        conn,
        "/stream-server-admin/applications/stream-server-public-keys?application_id=#{application.id}"
      )

    lv |> element("#add-key") |> render_click()

    assert has_element?(
             lv,
             ~s|input[name="stream_server_public_key[algorithm]"][value="RS256"]|
           )

    lv |> element("#algorithm-dropdown-button") |> render_click()

    for alg <- StreamServerPublicKey.supported_algorithms() do
      assert has_element?(lv, "#algorithm-option-#{alg}", alg)
    end

    refute has_element?(lv, "#algorithm-option-HS256")
  end

  test "adds a key with a chosen algorithm and lists it in the algorithm column",
       %{conn: conn} do
    application = application_fixture()

    {:ok, lv, _html} =
      live(
        conn,
        "/stream-server-admin/applications/stream-server-public-keys?application_id=#{application.id}"
      )

    lv |> element("#add-key") |> render_click()
    lv |> element("#algorithm-dropdown-button") |> render_click()
    lv |> element("#algorithm-option-ES384") |> render_click()

    assert has_element?(
             lv,
             ~s|input[name="stream_server_public_key[algorithm]"][value="ES384"]|
           )

    lv
    |> form("#key-form",
      stream_server_public_key: %{
        "name" => "es key",
        "key" => valid_public_key_pem(),
        "algorithm" => "ES384"
      }
    )
    |> render_submit()

    [loaded] = Applications.list_stream_server_public_keys(application.id)
    assert loaded.algorithm == "ES384"
    assert has_element?(lv, "#key-row-#{loaded.id} td", "ES384")
  end

  test "has no whole-row edit control and no control that changes the public key",
       %{conn: conn} do
    application = application_fixture()
    key = stream_server_public_key_fixture(application)

    {:ok, lv, _html} =
      live(
        conn,
        "/stream-server-admin/applications/stream-server-public-keys?application_id=#{application.id}"
      )

    refute has_element?(lv, "#edit-key-#{key.id}")

    # editing every attribute leaves the stored public key value unchanged
    lv |> element("#rename-key-#{key.id}") |> render_click()

    lv
    |> form("#rename-key-form", rename_key: %{"name" => "x"})
    |> render_submit()

    lv |> element("#edit-description-#{key.id}") |> render_click()

    lv
    |> form("#edit-description-form", key_description: %{"description" => "y"})
    |> render_submit()

    lv |> element("#enabled-key-#{key.id}") |> render_click()

    assert Applications.get_stream_server_public_key!(key.id).key == key.key
  end

  test "removes a stream server public key", %{conn: conn} do
    application = application_fixture()
    key = stream_server_public_key_fixture(application)

    {:ok, lv, _html} =
      live(
        conn,
        "/stream-server-admin/applications/stream-server-public-keys?application_id=#{application.id}"
      )

    lv |> element("#delete-key-#{key.id}") |> render_click()

    refute has_element?(lv, "#key-row-#{key.id}")
    assert Applications.list_stream_server_public_keys(application.id) == []

    assert_raise Ecto.NoResultsError, fn ->
      Applications.get_stream_server_public_key!(key.id)
    end
  end

  test "the keys table scrolls horizontally inside its container", %{conn: conn} do
    application = application_fixture()
    _key = stream_server_public_key_fixture(application)

    {:ok, lv, _html} =
      live(
        conn,
        "/stream-server-admin/applications/stream-server-public-keys?application_id=#{application.id}"
      )

    assert has_element?(lv, "#public-keys-section .overflow-x-auto #public-keys-table")
  end
end
