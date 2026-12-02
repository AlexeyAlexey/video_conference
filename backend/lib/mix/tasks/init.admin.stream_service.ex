defmodule Mix.Tasks.Init.Admin.StreamService do
  use Mix.Task

  require Logger

  alias VideoConference.AdminPortal.StreamService

  @shortdoc "Registers the admin-portal self stream service app, API key, and signing key"

  @moduledoc """
  Mirrors the stream server admin portal application in the admin portal:
  registers a stream service app with the same UUID, marks it `self` and
  enabled, stores the `aak_` secret as its enabled API key (encrypted),
  and generates a disabled signing key pair.

      mix init.admin.stream_service --app-id UUID --api-key aak_...
                                    [--host URL] [--algorithm ALG]
                                    [--name NAME]
                                    [--output-format plain|json]

  `--host` defaults to `http://localhost:4000`, `--algorithm` to `RS256`.
  """

  @impl true
  def run(args) do
    {opts, _argv, invalid} =
      OptionParser.parse(args,
        strict: [
          app_id: :string,
          api_key: :string,
          host: :string,
          algorithm: :string,
          name: :string,
          output_format: :string
        ]
      )

    if invalid != [] do
      Mix.raise("invalid options: #{Enum.map_join(invalid, ", ", &elem(&1, 0))}")
    end

    format = output_format(opts)

    app_id = opts[:app_id] || Mix.raise("missing required option --app-id")
    api_key = opts[:api_key] || Mix.raise("missing required option --api-key")
    host = opts[:host] || "http://localhost:4000"
    algorithm = opts[:algorithm] || "RS256"
    name = opts[:name] || "self"

    if format == :json, do: Logger.configure(level: :none)
    Mix.Task.run("app.config")

    case Application.ensure_all_started(:video_conference) do
      {:ok, _} -> :ok
      {:error, {app, reason}} -> Mix.raise("could not start #{app}: #{inspect(reason)}")
    end

    app =
      StreamService.create_app(%{"id" => app_id, "name" => name, "host" => host})
      |> bang!()

    StreamService.mark_app_self(app.id) |> bang!()
    StreamService.enable_app(app.id) |> bang!()

    StreamService.create_api_key(%{
      "name" => "bootstrap",
      "api_key" => api_key,
      "enabled" => true,
      "stream_service_app_id" => app.id
    })
    |> bang!()

    {:ok, _signing_key, _public_pem} =
      StreamService.generate_signing_key(%{
        "name" => "bootstrap",
        "algorithm" => algorithm,
        "stream_service_app_id" => app.id
      })
      |> generate!()

    emit(format, %{app_id: app.id, host: host}, fn ->
      Mix.shell().info("app_id: #{app.id}")
      Mix.shell().info("host:   #{host}")
      Mix.shell().info("Next:   mix init.stream_server_admin.stream_server --app-id #{app.id}")
    end)
  end

  defp output_format(opts) do
    case opts[:output_format] || "plain" do
      "plain" -> :plain
      "json" -> :json
      other -> Mix.raise("invalid --output-format #{inspect(other)}: expected plain or json")
    end
  end

  defp emit(:json, map, _plain), do: Mix.shell().info(Jason.encode!(map))
  defp emit(:plain, _map, plain), do: plain.()

  defp generate!({:ok, key, public_pem}), do: {:ok, key, public_pem}
  defp generate!(other), do: bang!(other)

  defp bang!({:ok, result}), do: result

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
