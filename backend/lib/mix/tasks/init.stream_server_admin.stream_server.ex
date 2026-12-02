defmodule Mix.Tasks.Init.StreamServerAdmin.StreamServer do
  use Mix.Task

  require Logger

  alias VideoConference.StreamServerAdminPortal.StreamServers

  @shortdoc "Registers a stream server in the portal, assigns the app, mints an ssak_ key"

  @moduledoc """
  Registers a stream server in the stream server admin portal, assigns
  the given application to it, and mints an enabled `ssak_` API key —
  the credential the stream server presents when fetching public keys.

  The `ssak_` secret is shown once and never stored; save it to the
  stream server's `ssak_key` file (`STREAM_ADMIN_API_KEY_FILE` /
  `STREAM_ADMIN_API_KEY`).

      mix init.stream_server_admin.stream_server --app-id UUID
                                                 [--host HOST] [--country CC]
                                                 [--cert-hash SHA256] [--name NAME]
                                                 [--output-format plain|json]

  `--host` defaults to `localhost:4443`, `--country` to `us`.
  """

  @impl true
  def run(args) do
    {opts, _argv, invalid} =
      OptionParser.parse(args,
        strict: [
          app_id: :string,
          host: :string,
          country: :string,
          cert_hash: :string,
          name: :string,
          output_format: :string
        ]
      )

    if invalid != [] do
      Mix.raise("invalid options: #{Enum.map_join(invalid, ", ", &elem(&1, 0))}")
    end

    format = output_format(opts)

    app_id = opts[:app_id] || Mix.raise("missing required option --app-id")
    host = opts[:host] || "localhost:4443"
    country = opts[:country] || "us"
    name = opts[:name] || host

    if format == :json, do: Logger.configure(level: :none)
    Mix.Task.run("app.config")

    case Application.ensure_all_started(:video_conference) do
      {:ok, _} -> :ok
      {:error, {app, reason}} -> Mix.raise("could not start #{app}: #{inspect(reason)}")
    end

    stream_server =
      StreamServers.create_stream_server(%{
        "name" => name,
        "host" => host,
        "country" => country,
        "cert_hash" => opts[:cert_hash]
      })
      |> bang!()

    assign!(stream_server.id, app_id)

    api_key =
      StreamServers.create_stream_server_api_key(%{
        "name" => "bootstrap",
        "stream_server_id" => stream_server.id,
        "enabled" => true
      })
      |> bang!()

    emit(
      format,
      %{stream_server_id: stream_server.id, api_key: api_key.plaintext_key},
      fn ->
        Mix.shell().info("stream_server_id: #{stream_server.id}")
        Mix.shell().info("api_key:          #{api_key.plaintext_key}  (shown once — save it)")

        Mix.shell().info(
          "Next: save the api_key to the stream server's ssak_key file " <>
            "(STREAM_ADMIN_API_KEY_FILE), then run mix init.admin.signing_key " <>
            "(requires mix phx.server running)"
        )
      end
    )
  end

  defp assign!(stream_server_id, app_id) do
    StreamServers.assign_application(stream_server_id, app_id)
  rescue
    Ecto.NoResultsError -> Mix.raise("stream server #{stream_server_id} not found")
    Ecto.ConstraintError -> Mix.raise("application #{app_id} not found in the portal")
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
