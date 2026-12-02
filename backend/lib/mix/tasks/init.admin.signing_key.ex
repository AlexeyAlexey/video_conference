defmodule Mix.Tasks.Init.Admin.SigningKey do
  use Mix.Task

  require Logger

  alias VideoConference.AdminPortal.StreamService
  alias VideoConference.AdminPortal.StreamService.{StreamServiceApp, StreamServiceSigningKey}
  alias VideoConference.Repo

  @shortdoc "Publishes and enables the self app's signing key via the portal API"

  @moduledoc """
  Publishes the `self` stream service app's unpublished signing key to
  the stream server admin portal's `public-keys` API — the remote call
  is real HTTP, so the backend endpoint must be running and reachable
  at the app host (`--host`, default `http://localhost:4000`, same as
  `mix phx.server`). The returned `key_id` is stored on the key, which
  is then enabled remotely and locally.

      mix init.admin.signing_key [--host URL] [--key-id SIGNING_KEY_UUID]
                                 [--output-format plain|json]

  When `--host` differs from the app's stored host it is updated first.
  Run `mix init.admin.stream_service` first — it creates the signing key
  this task publishes.
  """

  @impl true
  def run(args) do
    {opts, _argv, invalid} =
      OptionParser.parse(args,
        strict: [host: :string, key_id: :string, output_format: :string]
      )

    if invalid != [] do
      Mix.raise("invalid options: #{Enum.map_join(invalid, ", ", &elem(&1, 0))}")
    end

    format = output_format(opts)
    host = opts[:host] || "http://localhost:4000"

    if format == :json, do: Logger.configure(level: :none)
    Mix.Task.run("app.config")

    case Application.ensure_all_started(:video_conference) do
      {:ok, _} -> :ok
      {:error, {app, reason}} -> Mix.raise("could not start #{app}: #{inspect(reason)}")
    end

    app =
      Repo.get_by(StreamServiceApp, self: true) ||
        Mix.raise(
          "no stream service app is marked self — run mix init.admin.stream_service first"
        )

    app =
      if host != app.host do
        StreamService.edit_app_host(app.id, host) |> bang!()
      else
        app
      end

    if format == :plain do
      Mix.shell().info(
        "Publishing the self app's signing key via #{app.host} " <>
          "(requires mix phx.server reachable there)"
      )
    end

    key = select_signing_key(app, opts[:key_id])

    published =
      case StreamService.publish_signing_key(app, key) do
        {:ok, key} -> key
        {:error, status, body} -> Mix.raise(publish_error({status, body}, app.host))
        {:error, reason} -> Mix.raise(publish_error(reason, app.host))
      end

    StreamService.enable_signing_key(published.id) |> bang!()

    emit(format, %{key_id: published.key_id}, fn ->
      Mix.shell().info("key_id: #{published.key_id}")
      Mix.shell().info("Done — the self app can now sign stream-server JWTs.")
    end)
  end

  defp select_signing_key(app, key_id) do
    unpublished =
      app.id
      |> StreamService.list_signing_keys()
      |> Enum.reject(&StreamServiceSigningKey.published?/1)

    case {key_id, unpublished} do
      {nil, []} ->
        Mix.raise(
          "the self app has no unpublished signing key — " <>
            "run mix init.admin.stream_service to generate one"
        )

      {nil, [key]} ->
        key

      {nil, keys} ->
        ids = Enum.map_join(keys, "\n  ", & &1.id)

        Mix.raise(
          "the self app has #{length(keys)} unpublished signing keys; " <>
            "re-run with --key-id to pick one:\n  #{ids}"
        )

      {key_id, keys} ->
        Enum.find(keys, &(&1.id == key_id)) ||
          Mix.raise(
            "no unpublished signing key #{key_id} on the self app " <>
              "(already published, or belongs to another app)"
          )
    end
  end

  defp publish_error(:already_published, _host), do: "signing key is already published"

  defp publish_error(:no_enabled_api_key, _host),
    do: "the self app has no enabled API key — run mix init.admin.stream_service first"

  defp publish_error({status, body}, _host) when is_integer(status),
    do: "the portal at the app host returned #{status}: #{inspect(body)}"

  defp publish_error(%{__exception__: true} = exception, host),
    do: "could not reach the portal at #{host}: #{Exception.message(exception)}"

  defp publish_error(reason, host),
    do: "publishing via #{host} failed: #{inspect(reason)}"

  defp output_format(opts) do
    case opts[:output_format] || "plain" do
      "plain" -> :plain
      "json" -> :json
      other -> Mix.raise("invalid --output-format #{inspect(other)}: expected plain or json")
    end
  end

  defp emit(:json, map, _plain), do: Mix.shell().info(Jason.encode!(map))
  defp emit(:plain, _map, plain), do: plain.()

  defp bang!({:ok, result}), do: result

  defp bang!({:error, status, body}) when is_integer(status),
    do: Mix.raise("the portal at the app host returned #{status}: #{inspect(body)}")

  defp bang!({:error, %Ecto.Changeset{} = changeset}) do
    Mix.raise(
      Ecto.Changeset.traverse_errors(changeset, fn {message, opts} ->
        Regex.replace(~r"%{(\w+)}", message, fn _, key ->
          opts |> Keyword.get(String.to_existing_atom(key), key) |> to_string()
        end)
      end)
      |> Enum.map_join("; ", fn {field, messages} ->
        "#{field} #{Enum.join(messages, ", ")}"
      end)
    )
  end

  defp bang!({:error, reason}), do: Mix.raise("#{inspect(reason)}")
end
