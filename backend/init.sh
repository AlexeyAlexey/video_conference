#!/usr/bin/env bash
# init.sh — bootstrap a fresh deployment.
#
# Runs the three `mix init.*` tasks in sequence, feeding each task's JSON
# output into the next:
#
#   1. init.stream_server_admin.application   → portal app + aak_ secret
#   2. init.admin.stream_service              → self app + aak_ key
#   3. init.stream_server_admin.stream_server → stream server + ssak_ secret
#
# Usage:
#   ./init.sh [options]
#
# Options:
#   --app-name NAME      portal application name        (default: backend)
#   --host URL           this deployment's base URL     (default: http://localhost:4000)
#   --server-host HOST   stream server host:port        (default: localhost:4443)
#   --country CC         stream server ISO alpha-2 code (default: us)
#   --cert-hash SHA256   stream server TLS cert hash    (self-signed certs)
#   --ssak-file PATH     write the ssak_ secret to PATH (e.g. ../stream_server/ssak_key)
#   -h, --help           show this help
#
# Requires: dotenv-cli, jq, a configured .env.
# ./init.sh --app-name e2e-script --cert-hash <sha256> --ssak-file /tmp/ssak_test

set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="backend"
APP_HOST="http://localhost:4000"
SERVER_HOST="localhost:4443"
COUNTRY="us"
CERT_HASH=""
SSAK_FILE=""

die() { echo "init.sh: $*" >&2; exit 1; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --app-name)   APP_NAME="$2";    shift 2 ;;
    --host)       APP_HOST="$2";    shift 2 ;;
    --server-host) SERVER_HOST="$2"; shift 2 ;;
    --country)    COUNTRY="$2";     shift 2 ;;
    --cert-hash)  CERT_HASH="$2";   shift 2 ;;
    --ssak-file)  SSAK_FILE="$2";   shift 2 ;;
    -h|--help)    sed -n '2,25p' "$0"; exit 0 ;;
    *)            die "unknown option: $1 (try --help)" ;;
  esac
done

for cmd in dotenv jq mix; do
  command -v "$cmd" >/dev/null || die "required command not found: $cmd"
done
[[ -f .env ]] || die ".env not found — copy .env.example and adjust it"

echo "==> 1/3 portal application + aak_ key"
app_json=$(dotenv -e .env mix init.stream_server_admin.application \
  --name "$APP_NAME" --output-format json)
APP_ID=$(jq -r '.application_id' <<<"$app_json")
AAK=$(jq -r '.api_key' <<<"$app_json")
[[ "$APP_ID" =~ ^[0-9a-f-]{36}$ ]] || die "task 1 did not return an application id"

echo "==> 2/3 admin-portal self app + api key"
dotenv -e .env mix init.admin.stream_service \
  --app-id "$APP_ID" --api-key "$AAK" \
  --host "$APP_HOST"

echo "==> 3/3 stream server + assignment + ssak_ key"
server_args=(--app-id "$APP_ID" --host "$SERVER_HOST" --country "$COUNTRY" --output-format json)
[[ -n "$CERT_HASH" ]] && server_args+=(--cert-hash "$CERT_HASH")
server_json=$(dotenv -e .env mix init.stream_server_admin.stream_server "${server_args[@]}")
SERVER_ID=$(jq -r '.stream_server_id' <<<"$server_json")
SSAK=$(jq -r '.api_key' <<<"$server_json")

if [[ -n "$SSAK_FILE" ]]; then
  printf '%s' "$SSAK" > "$SSAK_FILE"
  chmod 600 "$SSAK_FILE"
fi

cat <<EOF

==> done
  application_id:   $APP_ID
  aak_ api_key:     $AAK
  stream_server_id: $SERVER_ID
  ssak_ api_key:    $SSAK
EOF
if [[ -n "$SSAK_FILE" ]]; then
  echo "  ssak_ written to: $SSAK_FILE"
else
  echo "  save the ssak_ secret to the stream server's ssak_key file (STREAM_ADMIN_API_KEY_FILE / STREAM_ADMIN_API_KEY)"
fi
