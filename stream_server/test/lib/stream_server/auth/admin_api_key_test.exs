defmodule StreamServer.Auth.AdminApiKeyTest do
  use ExUnit.Case, async: false

  alias StreamServer.Auth.AdminApiKey

  @moduletag :tmp_dir

  defp erase(scope), do: :persistent_term.erase({AdminApiKey, scope})

  defp assert_eventually(fun, attempts \\ 50)
  defp assert_eventually(fun, 0), do: assert(fun.())

  defp assert_eventually(fun, attempts) do
    if fun.() do
      assert true
    else
      Process.sleep(10)
      assert_eventually(fun, attempts - 1)
    end
  end

  test "env source: get/1 returns the env var value" do
    assert AdminApiKey.get() == "ssak_test_key"
  end

  test "file source: get/1 returns the file content trimmed", %{tmp_dir: dir} do
    path = Path.join(dir, "api_key")
    File.write!(path, "ssak_file_key\n")

    {:ok, _pid} = AdminApiKey.start_link(name: nil, source: {:file, path}, scope: :file_source)
    on_exit(fn -> erase(:file_source) end)

    assert AdminApiKey.get(:file_source) == "ssak_file_key"
  end

  test "file source: refresh picks up a rotated key without restart", %{tmp_dir: dir} do
    path = Path.join(dir, "api_key")
    File.write!(path, "ssak_old")

    {:ok, _pid} =
      AdminApiKey.start_link(
        name: nil,
        source: {:file, path},
        scope: :rotate,
        refresh_interval: 10
      )

    on_exit(fn -> erase(:rotate) end)

    assert AdminApiKey.get(:rotate) == "ssak_old"

    File.write!(path, "ssak_new")

    assert_eventually(fn -> AdminApiKey.get(:rotate) == "ssak_new" end)
  end

  test "file source: keeps the previous key when the file becomes unreadable", %{tmp_dir: dir} do
    path = Path.join(dir, "api_key")
    File.write!(path, "ssak_kept")

    {:ok, _pid} =
      AdminApiKey.start_link(
        name: nil,
        source: {:file, path},
        scope: :missing_file,
        refresh_interval: 10
      )

    on_exit(fn -> erase(:missing_file) end)

    File.rm!(path)
    Process.sleep(50)

    assert AdminApiKey.get(:missing_file) == "ssak_kept"
  end

  test "file source: keeps the previous key when the file becomes empty", %{tmp_dir: dir} do
    path = Path.join(dir, "api_key")
    File.write!(path, "ssak_kept")

    {:ok, _pid} =
      AdminApiKey.start_link(
        name: nil,
        source: {:file, path},
        scope: :empty_file,
        refresh_interval: 10
      )

    on_exit(fn -> erase(:empty_file) end)

    File.write!(path, "")
    Process.sleep(50)

    assert AdminApiKey.get(:empty_file) == "ssak_kept"
  end

  test "init raises when the key file is missing", %{tmp_dir: dir} do
    assert_raise File.Error, fn ->
      AdminApiKey.init(source: {:file, Path.join(dir, "missing")})
    end
  end

  test "init raises when the key file is empty", %{tmp_dir: dir} do
    path = Path.join(dir, "api_key")
    File.write!(path, "\n")

    assert_raise RuntimeError, ~r/is empty/, fn ->
      AdminApiKey.init(source: {:file, path})
    end
  end
end
