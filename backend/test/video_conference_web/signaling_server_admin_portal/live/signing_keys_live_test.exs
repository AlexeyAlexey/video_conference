defmodule VideoConferenceWeb.SignalingServerAdminPortal.SigningKeysLiveTest do
  use VideoConferenceWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import VideoConference.SignalingServerAdminPortalFixtures

  alias VideoConference.SignalingServerAdminPortal.KeyEncryption
  alias VideoConference.SignalingServerAdminPortal.Repo, as: PortalRepo
  alias VideoConference.SignalingServerAdminPortal.SigningKeys
  alias VideoConference.SignalingServerAdminPortal.SigningKeys.SigningKey

  setup %{conn: conn} do
    admin = admin_fixture()
    %{conn: log_in_signaling_server_admin(conn, admin), admin: admin}
  end

  test "redirects unauthenticated visitors to the log-in page", %{conn: _conn} do
    conn = build_conn()

    assert {:error, {:redirect, %{to: "/signaling-server-admin/log-in"}}} =
             live(conn, "/signaling-server-admin/signing-keys")
  end

  test "links to signing keys from the sidebar", %{conn: conn} do
    {:ok, lv, _html} = live(conn, "/signaling-server-admin/signing-keys")

    assert has_element?(
             lv,
             ~s|a#sidebar-signing-keys-link[href="/signaling-server-admin/signing-keys"]|
           )
  end

  test "shows an empty state when there are no keys", %{conn: conn} do
    {:ok, lv, _html} = live(conn, "/signaling-server-admin/signing-keys")

    assert has_element?(lv, "#no-signing-keys")
    refute has_element?(lv, "#signing-keys-table")
  end

  test "lists live signing keys with name, key id, algorithm, and masked public key",
       %{conn: conn} do
    key = signing_key_fixture(%{"name" => "prod"})
    deleted = signing_key_fixture(%{"name" => "gone"})
    {:ok, _} = SigningKeys.delete_signing_key(deleted)

    {:ok, lv, _html} = live(conn, "/signaling-server-admin/signing-keys")

    assert has_element?(lv, "#signing-key-row-#{key.id}", "prod")
    assert has_element?(lv, "#signing-key-row-#{key.id} td", key.id)
    assert has_element?(lv, "#signing-key-row-#{key.id} td", "RS256")
    assert has_element?(lv, "#reveal-key-#{key.id}", "BEGIN")
    refute has_element?(lv, "#signing-key-row-#{deleted.id}")
    refute render(lv) =~ "PRIVATE KEY"
  end

  test "adds a signing key by pasting a pair, storing only ciphertext", %{conn: conn} do
    {public_pem, private_pem} = signing_key_pair_fixture("RS256")

    {:ok, lv, _html} = live(conn, "/signaling-server-admin/signing-keys")

    lv |> element("#add-signing-key") |> render_click()

    assert has_element?(lv, "#add-signing-key-modal")
    assert has_element?(lv, "#paste-key-fields")

    lv
    |> form("#signing-key-form",
      signing_key: %{
        "name" => "prod",
        "algorithm" => "RS256",
        "public_key" => public_pem,
        "private_key" => private_pem,
        "enabled" => "true"
      }
    )
    |> render_submit()

    refute has_element?(lv, "#add-signing-key-modal")

    [key] = SigningKeys.list_signing_keys()
    assert key.name == "prod"
    assert key.private_key != private_pem
    assert {:ok, ^private_pem} = KeyEncryption.decrypt(key.private_key)

    html = render(lv)
    refute html =~ "PRIVATE KEY"
    assert has_element?(lv, "#signing-key-row-#{key.id}")
  end

  test "paste submit surfaces an error for an unparseable private key", %{conn: conn} do
    {:ok, lv, _html} = live(conn, "/signaling-server-admin/signing-keys")

    lv |> element("#add-signing-key") |> render_click()

    html =
      lv
      |> form("#signing-key-form",
        signing_key: %{
          "name" => "bad",
          "algorithm" => "RS256",
          "public_key" => "bogus",
          "private_key" => "bogus"
        }
      )
      |> render_submit()

    assert html =~ "is not a valid private key"
    assert has_element?(lv, "#add-signing-key-modal")
    assert SigningKeys.list_signing_keys() == []
  end

  test "paste submit surfaces an error when the key type does not fit the algorithm",
       %{conn: conn} do
    {public_pem, private_pem} = signing_key_pair_fixture("RS256")

    {:ok, lv, _html} = live(conn, "/signaling-server-admin/signing-keys")

    lv |> element("#add-signing-key") |> render_click()
    lv |> element("#algorithm-dropdown-button") |> render_click()
    lv |> element("#algorithm-option-ES256") |> render_click()

    html =
      lv
      |> form("#signing-key-form",
        signing_key: %{
          "name" => "misfit",
          "public_key" => public_pem,
          "private_key" => private_pem
        }
      )
      |> render_submit()

    assert html =~ "requires an EC P-256 private key"
    assert has_element?(lv, "#add-signing-key-modal")
    assert SigningKeys.list_signing_keys() == []
  end

  test "paste submit surfaces an error when the public key mismatches", %{conn: conn} do
    {_public_pem, private_pem} = signing_key_pair_fixture("RS256")
    {other_public_pem, _} = signing_key_pair_fixture("RS256")

    {:ok, lv, _html} = live(conn, "/signaling-server-admin/signing-keys")

    lv |> element("#add-signing-key") |> render_click()

    html =
      lv
      |> form("#signing-key-form",
        signing_key: %{
          "name" => "mismatch",
          "algorithm" => "RS256",
          "public_key" => other_public_pem,
          "private_key" => private_pem
        }
      )
      |> render_submit()

    assert html =~ "does not match the private key"
    assert has_element?(lv, "#add-signing-key-modal")
    assert SigningKeys.list_signing_keys() == []
  end

  test "live validation runs the pair checks on change", %{conn: conn} do
    {:ok, lv, _html} = live(conn, "/signaling-server-admin/signing-keys")

    lv |> element("#add-signing-key") |> render_click()

    html =
      lv
      |> form("#signing-key-form",
        signing_key: %{
          "name" => "n",
          "algorithm" => "RS256",
          "public_key" => "x",
          "private_key" => "bogus"
        }
      )
      |> render_change()

    assert html =~ "is not a valid private key"
  end

  test "generates a signing key and reveals the public key", %{conn: conn} do
    {:ok, lv, _html} = live(conn, "/signaling-server-admin/signing-keys")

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
    assert has_element?(lv, "#revealed-public-key", "BEGIN")
    assert has_element?(lv, "#copy-public-key")

    [key] = SigningKeys.list_signing_keys()
    assert key.name == "gen key"
    assert key.algorithm == "ES256"
    assert key.private_key != nil

    refute render(lv) =~ "PRIVATE KEY"
  end

  test "picking an algorithm updates the dropdown label", %{conn: conn} do
    {:ok, lv, _html} = live(conn, "/signaling-server-admin/signing-keys")

    lv |> element("#add-signing-key") |> render_click()

    assert has_element?(lv, "#algorithm-dropdown-button", "RS256")

    lv |> element("#algorithm-dropdown-button") |> render_click()
    lv |> element("#algorithm-option-EdDSA") |> render_click()

    assert has_element?(lv, "#algorithm-dropdown-button", "EdDSA")
  end

  test "algorithm dropdown offers only supported algorithms", %{conn: conn} do
    {:ok, lv, _html} = live(conn, "/signaling-server-admin/signing-keys")

    lv |> element("#add-signing-key") |> render_click()
    lv |> element("#algorithm-dropdown-button") |> render_click()

    for alg <- SigningKey.supported_algorithms() do
      assert has_element?(lv, "#algorithm-option-#{alg}", alg)
    end

    refute has_element?(lv, "#algorithm-option-HS256")
  end

  test "toggles a key's enabled flag via the checkbox", %{conn: conn} do
    key = signing_key_fixture(%{"enabled" => true})

    {:ok, lv, _html} = live(conn, "/signaling-server-admin/signing-keys")

    assert has_element?(lv, "#enabled-key-#{key.id}[checked]")

    lv |> element("#enabled-key-#{key.id}") |> render_click()

    assert SigningKeys.get_signing_key!(key.id).enabled == false
    refute has_element?(lv, "#enabled-key-#{key.id}[checked]")

    lv |> element("#enabled-key-#{key.id}") |> render_click()

    assert SigningKeys.get_signing_key!(key.id).enabled == true
    assert has_element?(lv, "#enabled-key-#{key.id}[checked]")
  end

  test "renames a key through the name pencil modal", %{conn: conn} do
    key = signing_key_fixture(%{"name" => "old name"})

    {:ok, lv, _html} = live(conn, "/signaling-server-admin/signing-keys")

    lv |> element("#rename-key-#{key.id}") |> render_click()

    assert has_element?(lv, "#rename-key-modal")

    lv
    |> form("#rename-key-form", rename_key: %{"name" => "new name"})
    |> render_submit()

    refute has_element?(lv, "#rename-key-modal")
    assert SigningKeys.get_signing_key!(key.id).name == "new name"
    assert has_element?(lv, "#signing-key-row-#{key.id}", "new name")
  end

  test "a stale rename surfaces the lock_version error in the modal", %{conn: conn} do
    key = signing_key_fixture()

    {:ok, lv, _html} = live(conn, "/signaling-server-admin/signing-keys")

    lv |> element("#rename-key-#{key.id}") |> render_click()

    {:ok, _} = SigningKeys.rename_signing_key(key.id, "concurrent rename")

    lv
    |> form("#rename-key-form", rename_key: %{"name" => "stale write"})
    |> render_submit()

    assert has_element?(lv, "#rename-key-modal", "is stale")
    assert SigningKeys.get_signing_key!(key.id).name == "concurrent rename"
  end

  test "a stale toggle surfaces a flash error", %{conn: conn} do
    key = signing_key_fixture(%{"enabled" => true})

    {:ok, lv, _html} = live(conn, "/signaling-server-admin/signing-keys")

    {:ok, _} = SigningKeys.rename_signing_key(key.id, "bumped")

    lv |> element("#enabled-key-#{key.id}") |> render_click()

    assert render(lv) =~ "is stale"
    assert SigningKeys.get_signing_key!(key.id).enabled == true
  end

  test "reveals the public key by clicking the masked cell", %{conn: conn} do
    key = signing_key_fixture()

    {:ok, lv, _html} = live(conn, "/signaling-server-admin/signing-keys")

    refute has_element?(lv, "#revealed-public-key")

    lv |> element("#reveal-key-#{key.id}") |> render_click()

    assert has_element?(lv, "#reveal-key-modal")
    assert has_element?(lv, "#revealed-public-key", "BEGIN")
    assert has_element?(lv, "#copy-public-key")
    refute render(lv) =~ "BEGIN PRIVATE KEY"
  end

  test "each row has an actions menu offering Remove", %{conn: conn} do
    key = signing_key_fixture()

    {:ok, lv, _html} = live(conn, "/signaling-server-admin/signing-keys")

    assert has_element?(lv, "#key-actions-button-#{key.id}")
    assert has_element?(lv, "#key-actions-menu-#{key.id} #delete-key-#{key.id}", "Remove")
  end

  test "delete asks for confirmation and confirm wipes the private key", %{conn: conn} do
    key = signing_key_fixture(%{"name" => "prod key"})

    {:ok, lv, _html} = live(conn, "/signaling-server-admin/signing-keys")

    lv |> element("#delete-key-#{key.id}") |> render_click()

    assert has_element?(lv, "#delete-key-modal")
    assert has_element?(lv, "#delete-key-message", "prod key")

    lv |> element("#confirm-delete-key") |> render_click()

    refute has_element?(lv, "#signing-key-row-#{key.id}")
    assert_raise Ecto.NoResultsError, fn -> SigningKeys.get_signing_key!(key.id) end

    row = PortalRepo.get(SigningKey, key.id)
    assert row.deleted_at != nil
    assert row.private_key == nil
  end
end
