import Config

# HOST accepts an IP literal ("0.0.0.0", "::") or a hostname ("localhost").
parse_ip = fn host ->
  charlist = String.to_charlist(host)

  case :inet.parse_address(charlist) do
    {:ok, ip} ->
      ip

    {:error, _} ->
      case :inet.gethostbyname(charlist) do
        {:ok, {:hostent, _, _, _, _, [ip | _]}} -> ip
        {:error, reason} -> raise "cannot resolve HOST #{inspect(host)}: #{inspect(reason)}"
      end
  end
end

config :stream_server, :options, %{
  transport: :h3,
  port: System.fetch_env!("PORT") |> String.to_integer(),
  certfile: System.fetch_env!("SSL_CERT_PATH"),
  keyfile: System.fetch_env!("SSL_KEY_PATH"),
  ip: parse_ip.(System.fetch_env!("HOST")),
  handler: StreamServer.WebtransportHandler
}

logger_level =
  if System.fetch_env!("MIX_ENV") == "dev" do
    :all
  else
    :info
  end

config :logger,
  level: logger_level,
  default_formatter: [
    format: "$time ( $metadata) [$level] $message\n",
    metadata: [:mfa, :line]
  ]

# Accept self-signed certificates for STREAM_ADMIN_URL requests.
# You should NOT enable this in a production env.
config :stream_server, :stream_admin_req_opts, connect_options: [transport_opts: []]
# connect_options: [transport_opts: [verify: :verify_none]]
