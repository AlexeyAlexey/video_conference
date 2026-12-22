#!/bin/bash
# Refresh a stream server's cert_hash record in the backend's admin DB after
# a media-cert rotation, so the serverCertificateHashes value handed to
# WebTransport clients matches the cert the service now presents.
# Usage: refresh_stream_cert_hash.sh <backend_host> <stream_host>:<port>
# <stream_host>:<port> must equal the `host` field of the stream server
# record (e.g. 130.94.29.85:4433). Run after certs.yml, before restarting
# stream_server.service — DB-first bounds the bad-creds window to the
# restart latency.
set -euo pipefail

backend_host="$1"
stream_host="$2"
cert="$(cd "$(dirname "$0")" && pwd)/../provision/certs/server.crt"

if [ ! -f "$cert" ]; then
  echo "no media cert at $cert — run provision/certs.yml first" >&2
  exit 1
fi

hash="$(openssl x509 -in "$cert" -outform DER | sha256sum | cut -d' ' -f1)"
echo "media cert hash: $hash"

ssh "backend@$backend_host" bash -s <<EOF
set -e
set -a
. /etc/backend/backend.env
set +a
/opt/backend/current/app/bin/backend eval '
  alias VideoConference.StreamServerAdminPortal.{Repo, StreamServers}
  alias VideoConference.StreamServerAdminPortal.StreamServers.StreamServer
  server = Repo.get_by!(StreamServer, host: "$stream_host")
  {:ok, _} = StreamServers.edit_stream_server_cert_hash(server.id, "$hash")
  IO.puts("cert_hash updated: " <> server.id)
'
EOF
