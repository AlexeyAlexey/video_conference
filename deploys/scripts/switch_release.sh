#!/bin/bash
# Atomically activate a pushed release, run migrations, restart the service.
# Usage: switch_release.sh <app> <host> <release_name>
set -euo pipefail

app="$1"
host="$2"
rel_name="$3"
remote="/opt/$app"

ssh "$app@$host" bash -s <<EOF
set -e
ln -sfn $remote/releases/$rel_name $remote/current.tmp
mv -T $remote/current.tmp $remote/current
set -a
. /etc/$app/$app.env
set +a
$remote/current/app/bin/migrate
sudo systemctl restart $app
EOF
