defmodule VideoConferenceWeb.AdminPortal.StreamServiceSigningKeysLiveTest do
  use VideoConferenceWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import Plug.Conn
  import VideoConference.AdminPortalFixtures
  import VideoConference.StreamServiceFixtures, except: [stub_remote: 1]

  alias VideoConference.AdminPortal.StreamService
  alias VideoConference.AdminPortal.StreamService.StreamServiceSigningKey
  alias VideoConference.AdminPortal.StreamService.KeyEncryption
  alias VideoConference.Repo

  @private_pem "-----BEGIN PRIVATE KEY-----\npastedprivatekey\n-----END PRIVATE KEY-----"

  # The remote call runs inside the LiveView process, so the stub plug
  # receives the test pid to report requests back to the test mailbox.
  defp stub_remote(plug) do
    test_pid = self()

    Application.put_env(:video_conference, :stream_service_rest_api,
      plug: fn conn -> plug.(test_pid, conn) end
    )

    on_exit(fn ->
      Application.delete_env(:video_conference, :stream_service_rest_api)
    end)
  end

  defp echo_remote(test_pid, conn, status \\ 200, body \\ ~s|{"key_id":"remote-key-id"}|) do
    {:ok, raw_body, conn} = read_body(conn)

    send(
      test_pid,
      {:remote_request,
       %{
         method: conn.method,
         request_path: conn.request_path,
         query_string: conn.query_string,
         x_api_key: get_req_header(conn, "x-api-key"),
         body: if(raw_body == "", do: nil, else: Jason.decode!(raw_body))
       }}
    )

    conn
    |> put_resp_content_type("application/json")
    |> send_resp(status, body)
  end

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
    app_fixture(%{"name" => "old app"})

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
    assert has_element?(lv, "#app-filter-dropdown button", "old app")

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
    app = enabled_app_fixture(%{"name" => "prod app"})
    api_key_fixture(app)
    key_id = Ecto.UUID.generate()
    public_pem = "-----BEGIN PUBLIC KEY-----\npub\n-----END PUBLIC KEY-----"

    stub_remote(fn test_pid, conn ->
      echo_remote(
        test_pid,
        conn,
        200,
        Jason.encode!(%{"key" => public_pem, "enabled" => true, "algorithm" => "RS256"})
      )
    end)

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
        "public_key" => public_pem,
        "private_key" => @private_pem,
        "enabled" => "true"
      }
    )
    |> render_submit()

    assert_received {:remote_request, get_request}
    assert get_request.method == "GET"
    assert get_request.request_path =~ "/public-keys/get"
    assert get_request.query_string == "key_id=#{key_id}"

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

  test "a pasted key with a key_id aborts on a remote mismatch", %{conn: conn} do
    app = enabled_app_fixture()
    api_key_fixture(app)
    public_pem = "-----BEGIN PUBLIC KEY-----\npub\n-----END PUBLIC KEY-----"

    stub_remote(fn test_pid, conn ->
      echo_remote(
        test_pid,
        conn,
        200,
        Jason.encode!(%{"key" => public_pem, "enabled" => false, "algorithm" => "RS256"})
      )
    end)

    {:ok, lv, _html} =
      live(conn, "/admin/stream-service/apps/signing-keys?app_id=#{app.id}")

    lv |> element("#add-signing-key") |> render_click()

    lv
    |> form("#signing-key-form",
      signing_key: %{
        "name" => "prod",
        "key_id" => Ecto.UUID.generate(),
        "algorithm" => "RS256",
        "public_key" => public_pem,
        "private_key" => @private_pem,
        "enabled" => "true"
      }
    )
    |> render_submit()

    assert has_element?(lv, "#add-signing-key-modal")
    assert render(lv) =~ "Remote server has a wrong enabled value"
    assert StreamService.list_signing_keys(app.id) == []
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

  test "picking an algorithm updates the dropdown label", %{conn: conn} do
    app = app_fixture()

    {:ok, lv, _html} =
      live(conn, "/admin/stream-service/apps/signing-keys?app_id=#{app.id}")

    lv |> element("#add-signing-key") |> render_click()

    assert has_element?(lv, "#algorithm-dropdown-button", "RS256")

    lv |> element("#algorithm-dropdown-button") |> render_click()
    lv |> element("#algorithm-option-EdDSA") |> render_click()

    assert has_element?(lv, "#algorithm-dropdown-button", "EdDSA")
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
    app = enabled_app_fixture()
    api_key_fixture(app)
    key = signing_key_fixture(app, %{"enabled" => true})

    stub_remote(fn test_pid, conn ->
      echo_remote(test_pid, conn, 200, Jason.encode!(%{key_id: key.key_id}))
    end)

    {:ok, lv, _html} =
      live(conn, "/admin/stream-service/apps/signing-keys?app_id=#{app.id}")

    lv |> element("#enabled-key-#{key.id}") |> render_click()

    assert_received {:remote_request, request}

    assert request.request_path ==
             "/stream-server-admin/api/application/public-keys/disable"

    assert request.body == %{"key_id" => key.key_id}
    assert StreamService.get_signing_key!(key.id).enabled == false
  end

  test "a remote failure on toggle shows an error and keeps the flag", %{conn: conn} do
    app = enabled_app_fixture()
    api_key_fixture(app)
    key = signing_key_fixture(app, %{"enabled" => true})

    stub_remote(fn test_pid, conn ->
      echo_remote(test_pid, conn, 404, ~s|{"errors":{"detail":"Not Found"}}|)
    end)

    {:ok, lv, _html} =
      live(conn, "/admin/stream-service/apps/signing-keys?app_id=#{app.id}")

    lv |> element("#enabled-key-#{key.id}") |> render_click()

    assert render(lv) =~ "key id may be stale"
    assert StreamService.get_signing_key!(key.id).enabled == true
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
    app = enabled_app_fixture()
    api_key_fixture(app)
    key = signing_key_fixture(app, %{"enabled" => false, "key_id" => nil})
    new_key_id = Ecto.UUID.generate()

    stub_remote(fn test_pid, conn ->
      echo_remote(
        test_pid,
        conn,
        200,
        Jason.encode!(%{
          "key" => key.public_key,
          "enabled" => false,
          "algorithm" => "RS256"
        })
      )
    end)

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
    assert updated.enabled == false
    assert updated.algorithm == "RS256"
    assert updated.name == key.name

    assert_received {:remote_request, request}
    assert request.method == "GET"

    assert request.request_path ==
             "/stream-server-admin/api/application/public-keys/get"

    refute_received {:remote_request, _request}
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
    app = enabled_app_fixture()
    api_key_fixture(app)
    key = signing_key_fixture(app, %{"name" => "prod key"})

    stub_remote(fn test_pid, conn ->
      echo_remote(test_pid, conn, 200, Jason.encode!(%{key_id: key.key_id}))
    end)

    {:ok, lv, _html} =
      live(conn, "/admin/stream-service/apps/signing-keys?app_id=#{app.id}")

    lv |> element("#delete-key-#{key.id}") |> render_click()

    assert has_element?(lv, "#delete-key-modal")
    assert has_element?(lv, "#delete-key-message", "prod key")

    lv |> element("#confirm-delete-key") |> render_click()

    assert_received {:remote_request, request}

    assert request.request_path ==
             "/stream-server-admin/api/application/public-keys/remove"

    assert request.body == %{"key_id" => key.key_id}

    refute has_element?(lv, "#signing-key-row-#{key.id}")

    assert_raise Ecto.NoResultsError, fn -> StreamService.get_signing_key!(key.id) end

    row = Repo.get(StreamServiceSigningKey, key.id)
    assert row.deleted_at != nil
    assert row.private_key == nil
  end

  test "a remote 404 on remove still deletes the key locally", %{conn: conn} do
    app = enabled_app_fixture()
    api_key_fixture(app)
    key = signing_key_fixture(app)

    stub_remote(fn test_pid, conn ->
      echo_remote(test_pid, conn, 404, ~s|{"errors":{"detail":"Not Found"}}|)
    end)

    {:ok, lv, _html} =
      live(conn, "/admin/stream-service/apps/signing-keys?app_id=#{app.id}")

    lv |> element("#delete-key-#{key.id}") |> render_click()
    lv |> element("#confirm-delete-key") |> render_click()

    refute has_element?(lv, "#signing-key-row-#{key.id}")
    assert Repo.get(StreamServiceSigningKey, key.id).deleted_at != nil
  end

  test "a remote failure on remove keeps the key", %{conn: conn} do
    app = enabled_app_fixture()
    api_key_fixture(app)
    key = signing_key_fixture(app)

    stub_remote(fn test_pid, conn ->
      echo_remote(test_pid, conn, 500, ~s|{"errors":{"detail":"boom"}}|)
    end)

    {:ok, lv, _html} =
      live(conn, "/admin/stream-service/apps/signing-keys?app_id=#{app.id}")

    lv |> element("#delete-key-#{key.id}") |> render_click()
    lv |> element("#confirm-delete-key") |> render_click()

    assert render(lv) =~ "Remote request failed (status 500)"
    assert has_element?(lv, "#signing-key-row-#{key.id}")
    assert Repo.get(StreamServiceSigningKey, key.id).deleted_at == nil
  end

  test "removing an unpublished key deletes locally with no remote call", %{conn: conn} do
    app = app_fixture()
    key = signing_key_fixture(app, %{"enabled" => false, "key_id" => nil})

    stub_remote(&echo_remote/2)

    {:ok, lv, _html} =
      live(conn, "/admin/stream-service/apps/signing-keys?app_id=#{app.id}")

    lv |> element("#delete-key-#{key.id}") |> render_click()
    lv |> element("#confirm-delete-key") |> render_click()

    refute has_element?(lv, "#signing-key-row-#{key.id}")
    assert Repo.get(StreamServiceSigningKey, key.id).deleted_at != nil
    refute_received {:remote_request, _request}
  end

  test "each row has an actions menu offering Publish and Remove", %{conn: conn} do
    app = app_fixture()
    key = signing_key_fixture(app)

    {:ok, lv, _html} =
      live(conn, "/admin/stream-service/apps/signing-keys?app_id=#{app.id}")

    assert has_element?(lv, "#key-actions-button-#{key.id}")
    assert has_element?(lv, "#key-actions-menu-#{key.id} #publish-key-#{key.id}", "Publish")
    assert has_element?(lv, "#key-actions-menu-#{key.id} #delete-key-#{key.id}", "Remove")
  end

  test "publishes a key via the actions menu", %{conn: conn} do
    app = enabled_app_fixture()
    api_key_fixture(app, %{"api_key" => "aak_publish_secret"})
    key = signing_key_fixture(app, %{"key_id" => nil, "enabled" => false})
    remote_key_id = Ecto.UUID.generate()

    stub_remote(fn test_pid, conn ->
      echo_remote(test_pid, conn, 200, Jason.encode!(%{key_id: remote_key_id}))
    end)

    {:ok, lv, _html} =
      live(conn, "/admin/stream-service/apps/signing-keys?app_id=#{app.id}")

    lv |> element("#publish-key-#{key.id}") |> render_click()

    assert StreamService.get_signing_key!(key.id).key_id == remote_key_id
    assert render(lv) =~ "Signing key published"

    assert_received {:remote_request, request}

    assert request.request_path ==
             "/stream-server-admin/api/application/public-keys/add"

    assert request.body["external_id"] == key.id
    assert request.body["public_key"] == key.public_key
    refute Map.has_key?(request.body, "private_key")
  end

  test "Publish is disabled with a tooltip on a published key", %{conn: conn} do
    app = app_fixture()
    api_key_fixture(app)
    key = signing_key_fixture(app)

    {:ok, lv, _html} =
      live(conn, "/admin/stream-service/apps/signing-keys?app_id=#{app.id}")

    assert has_element?(
             lv,
             ~s|#publish-key-wrapper-#{key.id}[title="Key is already published"]|
           )

    assert has_element?(lv, "#publish-key-#{key.id}[disabled]")
    assert has_element?(lv, "#key-actions-menu-#{key.id} li.disabled #publish-key-#{key.id}")
  end

  test "the key id edit button is enabled on an unpublished key", %{conn: conn} do
    app = app_fixture()
    key = signing_key_fixture(app, %{"key_id" => nil, "enabled" => false})

    {:ok, lv, _html} =
      live(conn, "/admin/stream-service/apps/signing-keys?app_id=#{app.id}")

    assert has_element?(
             lv,
             ~s|#edit-keyid-wrapper-#{key.id}[title="Edit key id"]|
           )

    refute has_element?(lv, "#edit-keyid-#{key.id}[disabled]")
  end

  test "Publish is disabled with a tooltip when the app has no enabled API key",
       %{conn: conn} do
    app = enabled_app_fixture()
    _disabled = api_key_fixture(app, %{"enabled" => false})
    key = signing_key_fixture(app, %{"key_id" => nil, "enabled" => false})

    {:ok, lv, _html} =
      live(conn, "/admin/stream-service/apps/signing-keys?app_id=#{app.id}")

    assert has_element?(
             lv,
             ~s|#publish-key-wrapper-#{key.id}[title="No enabled API key"]|
           )

    assert has_element?(lv, "#publish-key-#{key.id}[disabled]")
  end

  test "Publish is disabled with a tooltip when the app is disabled",
       %{conn: conn} do
    app = app_fixture()
    api_key_fixture(app)
    key = signing_key_fixture(app, %{"key_id" => nil, "enabled" => false})

    {:ok, lv, _html} =
      live(conn, "/admin/stream-service/apps/signing-keys?app_id=#{app.id}")

    assert has_element?(
             lv,
             ~s|#publish-key-wrapper-#{key.id}[title="No enabled API key"]|
           )

    assert has_element?(lv, "#publish-key-#{key.id}[disabled]")
  end

  test "publish failure shows an error and leaves key_id unset", %{conn: conn} do
    app = enabled_app_fixture()
    api_key_fixture(app)
    key = signing_key_fixture(app, %{"key_id" => nil, "enabled" => false})

    stub_remote(fn test_pid, conn ->
      echo_remote(test_pid, conn, 500, ~s|{"errors":{"detail":"boom"}}|)
    end)

    {:ok, lv, _html} =
      live(conn, "/admin/stream-service/apps/signing-keys?app_id=#{app.id}")

    lv |> element("#publish-key-#{key.id}") |> render_click()

    assert render(lv) =~ "Remote request failed (status 500)"
    assert StreamService.get_signing_key!(key.id).key_id == nil
  end

  test "the key id edit button is disabled with a tooltip on a published key",
       %{conn: conn} do
    app = app_fixture()
    api_key_fixture(app)
    key = signing_key_fixture(app, %{"enabled" => true})

    {:ok, lv, _html} =
      live(conn, "/admin/stream-service/apps/signing-keys?app_id=#{app.id}")

    assert has_element?(
             lv,
             ~s|#edit-keyid-wrapper-#{key.id}[title="Key is already published"]|
           )

    assert has_element?(lv, "#edit-keyid-#{key.id}[disabled]")
  end

  test "setting an unknown key_id on an unpublished key surfaces the error", %{conn: conn} do
    app = enabled_app_fixture()
    api_key_fixture(app)
    key = signing_key_fixture(app, %{"enabled" => false, "key_id" => nil})
    new_key_id = Ecto.UUID.generate()

    stub_remote(fn test_pid, conn ->
      echo_remote(test_pid, conn, 404, ~s|{"errors":{"detail":"Not Found"}}|)
    end)

    {:ok, lv, _html} =
      live(conn, "/admin/stream-service/apps/signing-keys?app_id=#{app.id}")

    lv |> element("#edit-keyid-#{key.id}") |> render_click()

    lv
    |> form("#keyid-form", key_id_form: %{"key_id" => new_key_id})
    |> render_submit()

    assert render(lv) =~ "key id may be stale"
    assert StreamService.get_signing_key!(key.id).key_id == nil
  end

  test "setting a non-UUID key_id is rejected without a remote call", %{conn: conn} do
    app = app_fixture()
    api_key_fixture(app)
    key = signing_key_fixture(app, %{"enabled" => false, "key_id" => nil})

    stub_remote(fn test_pid, conn ->
      echo_remote(test_pid, conn, 404, ~s|{"errors":{"detail":"Not Found"}}|)
    end)

    {:ok, lv, _html} =
      live(conn, "/admin/stream-service/apps/signing-keys?app_id=#{app.id}")

    lv |> element("#edit-keyid-#{key.id}") |> render_click()

    lv
    |> form("#keyid-form", key_id_form: %{"key_id" => "asdasdasd"})
    |> render_submit()

    assert render(lv) =~ "Key id must be a valid UUID"
    assert StreamService.get_signing_key!(key.id).key_id == nil
    refute_received {:remote_request, _request}
  end

  test "setting a key_id on an unpublished key fetches the remote record", %{
    conn: conn
  } do
    app = enabled_app_fixture()
    api_key_fixture(app)
    key = signing_key_fixture(app, %{"enabled" => false, "key_id" => nil})
    new_key_id = Ecto.UUID.generate()

    stub_remote(fn test_pid, conn ->
      echo_remote(
        test_pid,
        conn,
        200,
        Jason.encode!(%{
          "key" => key.public_key,
          "enabled" => false,
          "algorithm" => "RS256"
        })
      )
    end)

    {:ok, lv, _html} =
      live(conn, "/admin/stream-service/apps/signing-keys?app_id=#{app.id}")

    lv |> element("#edit-keyid-#{key.id}") |> render_click()

    lv
    |> form("#keyid-form", key_id_form: %{"key_id" => new_key_id})
    |> render_submit()

    updated = StreamService.get_signing_key!(key.id)
    assert updated.key_id == new_key_id
    assert updated.enabled == false
    assert updated.algorithm == "RS256"

    assert_received {:remote_request, request}
    assert request.method == "GET"
    assert request.request_path =~ "public-keys/get"

    refute_received {:remote_request, _request}
  end

  test "a mismatched remote record surfaces an error comparing both values", %{conn: conn} do
    app = enabled_app_fixture()
    api_key_fixture(app)
    key = signing_key_fixture(app, %{"enabled" => false, "key_id" => nil})
    new_key_id = Ecto.UUID.generate()

    stub_remote(fn test_pid, conn ->
      echo_remote(
        test_pid,
        conn,
        200,
        Jason.encode!(%{
          "key" => key.public_key,
          "enabled" => false,
          "algorithm" => "EdDSA"
        })
      )
    end)

    {:ok, lv, _html} =
      live(conn, "/admin/stream-service/apps/signing-keys?app_id=#{app.id}")

    lv |> element("#edit-keyid-#{key.id}") |> render_click()

    lv
    |> form("#keyid-form", key_id_form: %{"key_id" => new_key_id})
    |> render_submit()

    assert render(lv) =~ "Remote server has a wrong algorithm value"
    assert render(lv) =~ "EdDSA"
    assert render(lv) =~ "RS256"

    assert StreamService.get_signing_key!(key.id).key_id == nil
  end
end
