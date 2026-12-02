#!/usr/bin/env bash
# init.sh — bootstrap a fresh deployment.
#
# Runs the four `mix init.*` tasks in sequence, feeding each task's JSON
# output into the next:
#
#   1. init.stream_server_admin.application   → portal app + aak_ secret
#   2. init.admin.stream_service              → self app + aak_ key + signing key
#   3. init.stream_server_admin.stream_server → stream server + ssak_ secret
#   4. init.admin.signing_key                 → publish + enable signing key
#      (requires the endpoint reachable at --host; for a local host the
#      script starts `mix phx.server` itself and stops it when done)
#
# Usage:
#   ./init.sh [options]
#
# Options:
#   --app-name NAME      portal application name        (default: backend)
#   --host URL           this deployment's base URL     (default: http://localhost:4000)
#   --algorithm ALG      JWT signing algorithm          (default: RS256)
#   --server-host HOST   stream server host:port        (default: localhost:4443)
#   --country CC         stream server ISO alpha-2 code (default: us)
#   --cert-hash SHA256   stream server TLS cert hash    (self-signed certs)
#   --ssak-file PATH     write the ssak_ secret to PATH (e.g. ../stream_server/ssak_key)
#   --no-server          do not auto-start phx.server; fail if --host unreachable
#   -h, --help           show this help
#
# Requires: dotenv-cli, jq, curl, a configured .env.
# ./init.sh --app-name e2e-script --cert-hash <sha256> --ssak-file /tmp/ssak_test

set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="backend"
APP_HOST="http://localhost:4000"
ALGORITHM="RS256"
SERVER_HOST="localhost:4443"
COUNTRY="us"
CERT_HASH=""
SSAK_FILE=""
NO_SERVER=0

die() { echo "init.sh: $*" >&2; exit 1; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --app-name)   APP_NAME="$2";    shift 2 ;;
    --host)       APP_HOST="$2";    shift 2 ;;
    --algorithm)  ALGORITHM="$2";   shift 2 ;;
    --server-host) SERVER_HOST="$2"; shift 2 ;;
    --country)    COUNTRY="$2";     shift 2 ;;
    --cert-hash)  CERT_HASH="$2";   shift 2 ;;
    --ssak-file)  SSAK_FILE="$2";   shift 2 ;;
    --no-server)  NO_SERVER=1;      shift ;;
    -h|--help)    sed -n '2,33p' "$0"; exit 0 ;;
    *)            die "unknown option: $1 (try --help)" ;;
  esac
done

for cmd in dotenv jq curl mix; do
  command -v "$cmd" >/dev/null || die "required command not found: $cmd"
done
[[ -f .env ]] || die ".env not found — copy .env.example and adjust it"

CHECK_URL="$APP_HOST/stream-server-admin/log-in"

endpoint_up() {
  [[ "$(curl -s -o /dev/null -w '%{http_code}' --max-time 3 "$CHECK_URL" 2>/dev/null)" == "200" ]]
}

local_host() {
  case "$APP_HOST" in
    *://localhost*|*://127.*|*://0.0.0.0*|*://\[::1\]*) return 0 ;;
    *) return 1 ;;
  esac
}

SERVER_PID=""
cleanup() {
  if [[ -n "$SERVER_PID" ]]; then
    kill -- "$SERVER_PID" 2>/dev/null || true
    wait "${SERVER_PID#-}" 2>/dev/null || true
  fi
}
trap cleanup EXIT

echo "==> 1/4 portal application + aak_ key"
app_json=$(dotenv -e .env mix init.stream_server_admin.application \
  --name "$APP_NAME" --output-format json)
APP_ID=$(jq -r '.application_id' <<<"$app_json")
AAK=$(jq -r '.api_key' <<<"$app_json")
[[ "$APP_ID" =~ ^[0-9a-f-]{36}$ ]] || die "task 1 did not return an application id"

echo "==> 2/4 admin-portal self app + api key + signing key"
dotenv -e .env mix init.admin.stream_service \
  --app-id "$APP_ID" --api-key "$AAK" \
  --host "$APP_HOST" --algorithm "$ALGORITHM"

echo "==> 3/4 stream server + assignment + ssak_ key"
server_args=(--app-id "$APP_ID" --host "$SERVER_HOST" --country "$COUNTRY" --output-format json)
[[ -n "$CERT_HASH" ]] && server_args+=(--cert-hash "$CERT_HASH")
server_json=$(dotenv -e .env mix init.stream_server_admin.stream_server "${server_args[@]}")
SERVER_ID=$(jq -r '.stream_server_id' <<<"$server_json")
SSAK=$(jq -r '.api_key' <<<"$server_json")

echo "==> 4/4 publish + enable signing key"
if ! endpoint_up; then
  if [[ "$NO_SERVER" -eq 1 ]] || ! local_host; then
    die "endpoint not reachable at $APP_HOST — start 'mix phx.server' first (or drop --no-server for a local host)"
  fi
  echo "    starting mix phx.server (will be stopped when the script exits)..."
  if command -v setsid >/dev/null; then
    setsid dotenv -e .env mix phx.server >/dev/null 2>&1 &
    SERVER_PID="-$!"
  else
    dotenv -e .env mix phx.server >/dev/null 2>&1 &
    SERVER_PID="$!"
  fi
  for _ in $(seq 1 60); do
    endpoint_up && break
    sleep 1
  done
  endpoint_up || die "phx.server did not come up at $APP_HOST within 60s"
fi

dotenv -e .env mix init.admin.signing_key --host "$APP_HOST"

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
