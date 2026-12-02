defmodule Mix.Tasks.Init.StreamServerAdmin.Application do
  use Mix.Task

  require Logger

  alias VideoConference.StreamServerAdminPortal.Applications

  @shortdoc "Creates a stream server admin portal application and an aak_ API key"

  @moduledoc """
  Creates an enabled application and an enabled `aak_` API key in the
  stream server admin portal, then prints the application UUID and the
  plaintext secret — the inputs for `mix init.admin.stream_service`.

  The secret is shown once and never stored; save it.

      mix init.stream_server_admin.application [--name NAME]
                                               [--output-format plain|json]
  """

  @impl true
  def run(args) do
    {opts, _argv, invalid} =
      OptionParser.parse(args, strict: [name: :string, output_format: :string])

    if invalid != [] do
      Mix.raise("invalid options: #{Enum.map_join(invalid, ", ", &elem(&1, 0))}")
    end

    format = output_format(opts)
    # JSON consumers get a bare object on stdout: silence app boot and
    # query logs. `app.config` evaluates runtime.exs (skipped by
    # `app.start` only in that it also stops :logger — which would reset
    # the level and stay dead under `mix test` where the app is already
    # running).
    if format == :json, do: Logger.configure(level: :none)
    Mix.Task.run("app.config")

    case Application.ensure_all_started(:video_conference) do
      {:ok, _} -> :ok
      {:error, {app, reason}} -> Mix.raise("could not start #{app}: #{inspect(reason)}")
    end

    name = opts[:name] || "backend"

    application =
      Applications.create_application(%{"name" => name, "enabled" => true})
      |> bang!()

    api_key =
      Applications.create_api_key(%{
        "name" => "bootstrap",
        "application_id" => application.id,
        "enabled" => true
      })
      |> bang!()

    emit(format, %{application_id: application.id, api_key: api_key.plaintext_key}, fn ->
      Mix.shell().info("application_id: #{application.id}")
      Mix.shell().info("api_key:        #{api_key.plaintext_key}  (shown once — save it)")

      Mix.shell().info(
        "Next: mix init.admin.stream_service " <>
          "--app-id #{application.id} --api-key #{api_key.plaintext_key}"
      )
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
