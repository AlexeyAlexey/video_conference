defmodule VideoConferenceWeb.AdminPortal.StreamServiceSigningKeysLiveTest do
  use VideoConferenceWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import VideoConference.AdminPortalFixtures
  import VideoConference.StreamServiceFixtures

  alias VideoConference.AdminPortal.StreamService
  alias VideoConference.AdminPortal.StreamService.StreamServiceSigningKey
  alias VideoConference.AdminPortal.StreamService.KeyEncryption
  alias VideoConference.Repo

  @private_pem "-----BEGIN PRIVATE KEY-----\npastedprivatekey\n-----END PRIVATE KEY-----"

  setup %{conn: conn} do
    admin = admin_fixture()
    %{conn: log_in_admin(conn, admin), admin: admin}
  end

  test "redirects unauthenticated visitors to the log-in page", %{conn: _conn} do
    conn = build_conn()

    assert {:error, {:redirect, %{to: "/admin/log-in"}}} =
             live(conn, "/admin/stream-service/apps/signing-keys")
  end

  test "links to stream service signing keys from the sidebar", %{conn: conn} do
    {:ok, lv, _html} = live(conn, "/admin/stream-service/apps/signing-keys")

    assert has_element?(
             lv,
             ~s|a#sidebar-stream-service-signing-keys-link[href="/admin/stream-service/apps/signing-keys"]|
           )
  end

  test "prompts to select an app before listing keys or adding one", %{conn: conn} do
    _app = app_fixture()

    {:ok, lv, _html} = live(conn, "/admin/stream-service/apps/signing-keys")

    assert has_element?(lv, "#select-app-prompt")
    refute has_element?(lv, "#signing-keys-table")
    refute has_element?(lv, "#add-signing-key")
  end

  test "filter options are app names and picking one lists that app's keys",
       %{conn: conn} do
    app = app_fixture(%{"name" => "prod app"})
    other = app_fixture(%{"name" => "staging app"})
    deleted = app_fixture(%{"name" => "old app"})
    {:ok, _} = StreamService.delete_app(deleted)

    key = signing_key_fixture(app, %{"name" => "key-one"})
    other_key = signing_key_fixture(other)

    {:ok, lv, _html} = live(conn, "/admin/stream-service/apps/signing-keys")

    lv |> element("#app-filter-dropdown-button") |> render_click()

    assert has_element?(
             lv,
             ~s|#app-filter-dropdown button[phx-value-id="#{app.id}"]|,
             "prod app"
           )

    refute has_element?(lv, "#app-filter-option-none")
    refute has_element?(lv, "#app-filter-dropdown button", "old app")

    lv
    |> element(~s|#app-filter-dropdown button[phx-value-id="#{app.id}"]|)
    |> render_click()

    assert_patch(lv, "/admin/stream-service/apps/signing-keys?app_id=#{app.id}")

    assert has_element?(lv, "#signing-key-row-#{key.id}")
    refute has_element?(lv, "#signing-key-row-#{other_key.id}")
    refute has_element?(lv, "#select-app-prompt")
  end

  test "opening the page with an app_id param lists that app's keys", %{conn: conn} do
    app = app_fixture()
    key = signing_key_fixture(app)

    {:ok, lv, _html} =
      live(conn, "/admin/stream-service/apps/signing-keys?app_id=#{app.id}")

    assert has_element?(lv, "#signing-key-row-#{key.id}")
    refute has_element?(lv, "#select-app-prompt")
  end

  test "shows an empty state when the app has no keys", %{conn: conn} do
    app = app_fixture()

    {:ok, lv, _html} =
      live(conn, "/admin/stream-service/apps/signing-keys?app_id=#{app.id}")

    assert has_element?(lv, "#no-signing-keys")
    refute has_element?(lv, "#signing-keys-table")
  end

  test "adds a signing key by pasting a pair, storing only ciphertext", %{conn: conn} do
    app = app_fixture(%{"name" => "prod app"})
    key_id = Ecto.UUID.generate()

    {:ok, lv, _html} =
      live(conn, "/admin/stream-service/apps/signing-keys?app_id=#{app.id}")

    lv |> element("#add-signing-key") |> render_click()

    assert has_element?(lv, "#add-signing-key-modal")
    assert has_element?(lv, "#add-signing-key-app", "prod app")
    assert has_element?(lv, "#paste-key-fields")

    lv
    |> form("#signing-key-form",
      signing_key: %{
        "name" => "prod",
        "key_id" => key_id,
        "algorithm" => "RS256",
        "public_key" => "-----BEGIN PUBLIC KEY-----\npub\n-----END PUBLIC KEY-----",
        "private_key" => @private_pem
      }
    )
    |> render_submit()

    refute has_element?(lv, "#add-signing-key-modal")

    [key] = StreamService.list_signing_keys(app.id)
    assert key.name == "prod"
    assert key.key_id == key_id
    assert key.private_key != @private_pem
    assert {:ok, @private_pem} = KeyEncryption.decrypt(key.private_key)

    html = render(lv)
    refute html =~ "pastedprivatekey"
    assert has_element?(lv, "#signing-key-row-#{key.id}")
  end

  test "a pasted key without key_id is created disabled", %{conn: conn} do
    app = app_fixture()

    {:ok, lv, _html} =
      live(conn, "/admin/stream-service/apps/signing-keys?app_id=#{app.id}")

    lv |> element("#add-signing-key") |> render_click()

    lv
    |> form("#signing-key-form",
      signing_key: %{
        "name" => "nokid",
        "public_key" => "pub",
        "private_key" => "priv",
        "enabled" => "true"
      }
    )
    |> render_submit()

    [key] = StreamService.list_signing_keys(app.id)
    assert key.enabled == false
    assert key.key_id == nil
  end

  test "generates a signing key and shows the public key once", %{conn: conn} do
    app = app_fixture()

    {:ok, lv, _html} =
      live(conn, "/admin/stream-service/apps/signing-keys?app_id=#{app.id}")

    lv |> element("#add-signing-key") |> render_click()
    lv |> element("#key-mode-generate") |> render_click()

    assert has_element?(lv, "#generate-key-note")
    refute has_element?(lv, "#paste-key-fields")

    lv |> element("#algorithm-dropdown-button") |> render_click()
    lv |> element("#algorithm-option-ES256") |> render_click()

    lv
    |> form("#signing-key-form",
      signing_key: %{"name" => "gen key", "algorithm" => "ES256"}
    )
    |> render_submit()

    assert has_element?(lv, "#reveal-key-modal")
    assert has_element?(lv, "#revealed-public-key", "BEGIN PUBLIC KEY")

    [key] = StreamService.list_signing_keys(app.id)
    assert key.name == "gen key"
    assert key.algorithm == "ES256"
    assert key.private_key != nil

    html = render(lv)
    refute html =~ "BEGIN PRIVATE KEY"
  end

  test "algorithm dropdown offers only supported algorithms", %{conn: conn} do
    app = app_fixture()

    {:ok, lv, _html} =
      live(conn, "/admin/stream-service/apps/signing-keys?app_id=#{app.id}")

    lv |> element("#add-signing-key") |> render_click()
    lv |> element("#algorithm-dropdown-button") |> render_click()

    for alg <- StreamServiceSigningKey.supported_algorithms() do
      assert has_element?(lv, "#algorithm-option-#{alg}", alg)
    end

    refute has_element?(lv, "#algorithm-option-HS256")
  end

  test "toggles a key's enabled flag", %{conn: conn} do
    app = app_fixture()
    key = signing_key_fixture(app, %{"enabled" => true})

    {:ok, lv, _html} =
      live(conn, "/admin/stream-service/apps/signing-keys?app_id=#{app.id}")

    lv |> element("#enabled-key-#{key.id}") |> render_click()

    assert StreamService.get_signing_key!(key.id).enabled == false
  end

  test "enabling a key without key_id shows an error", %{conn: conn} do
    app = app_fixture()
    key = signing_key_fixture(app, %{"enabled" => false, "key_id" => nil})

    {:ok, lv, _html} =
      live(conn, "/admin/stream-service/apps/signing-keys?app_id=#{app.id}")

    lv |> element("#enabled-key-#{key.id}") |> render_click()

    assert render(lv) =~ "must be set before the key can be enabled"
    assert StreamService.get_signing_key!(key.id).enabled == false
  end

  test "renames a key through the modal", %{conn: conn} do
    app = app_fixture()
    key = signing_key_fixture(app, %{"name" => "old name"})

    {:ok, lv, _html} =
      live(conn, "/admin/stream-service/apps/signing-keys?app_id=#{app.id}")

    lv |> element("#rename-key-#{key.id}") |> render_click()

    assert has_element?(lv, "#rename-key-modal")

    lv
    |> form("#rename-key-form", rename_key: %{"name" => "new name"})
    |> render_submit()

    refute has_element?(lv, "#rename-key-modal")
    assert StreamService.get_signing_key!(key.id).name == "new name"
  end

  test "edits a key_id through the modal", %{conn: conn} do
    app = app_fixture()
    key = signing_key_fixture(app, %{"enabled" => false, "key_id" => nil})
    new_key_id = Ecto.UUID.generate()

    {:ok, lv, _html} =
      live(conn, "/admin/stream-service/apps/signing-keys?app_id=#{app.id}")

    lv |> element("#edit-keyid-#{key.id}") |> render_click()

    assert has_element?(lv, "#keyid-modal")

    lv
    |> form("#keyid-form", key_id_form: %{"key_id" => new_key_id})
    |> render_submit()

    refute has_element?(lv, "#keyid-modal")

    updated = StreamService.get_signing_key!(key.id)
    assert updated.key_id == new_key_id
    assert updated.name == key.name
  end

  test "reveals the public key by clicking the masked cell", %{conn: conn} do
    app = app_fixture()
    key = signing_key_fixture(app)

    {:ok, lv, _html} =
      live(conn, "/admin/stream-service/apps/signing-keys?app_id=#{app.id}")

    refute has_element?(lv, "#revealed-public-key")

    lv |> element("#reveal-key-#{key.id}") |> render_click()

    assert has_element?(lv, "#reveal-key-modal")
    assert has_element?(lv, "#revealed-public-key", "BEGIN PUBLIC KEY")
    assert has_element?(lv, "#copy-public-key")
    refute render(lv) =~ "BEGIN PRIVATE KEY"
  end

  test "delete asks for confirmation and confirm wipes the private key", %{conn: conn} do
    app = app_fixture()
    key = signing_key_fixture(app, %{"name" => "prod key"})

    {:ok, lv, _html} =
      live(conn, "/admin/stream-service/apps/signing-keys?app_id=#{app.id}")

    lv |> element("#delete-key-#{key.id}") |> render_click()

    assert has_element?(lv, "#delete-key-modal")
    assert has_element?(lv, "#delete-key-message", "prod key")

    lv |> element("#confirm-delete-key") |> render_click()

    refute has_element?(lv, "#signing-key-row-#{key.id}")

    assert_raise Ecto.NoResultsError, fn -> StreamService.get_signing_key!(key.id) end

    row = Repo.get(StreamServiceSigningKey, key.id)
    assert row.deleted_at != nil
    assert row.private_key == nil
  end
end
