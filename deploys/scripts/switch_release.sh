#!/bin/bash
# Atomically activate a pushed release, run migrations, restart the service.
# Usage: switch_release.sh <app> <host> [release_name]
# When release_name is omitted, the newest release on the host is activated.
set -euo pipefail

app="$1"
host="$2"
rel_name="${3:-}"
remote="/opt/$app"

if [ -z "$rel_name" ]; then
  rel_name="$(ssh "$app@$host" "find $remote/releases -mindepth 1 -maxdepth 1 -type d -printf '%f\n' 2>/dev/null | sort | tail -n1")"
fi
if [ -z "$rel_name" ]; then
  echo "no release given and none found under $remote/releases on $host" >&2
  exit 1
fi

ssh "$app@$host" bash -s <<EOF
set -e
ln -sfn $remote/releases/$rel_name $remote/current.tmp
mv -T $remote/current.tmp $remote/current
if [ -x $remote/current/app/bin/migrate ]; then
  set -a
  . /etc/$app/$app.env
  set +a
  $remote/current/app/bin/migrate
fi
sudo systemctl restart $app
EOF
