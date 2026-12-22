#!/bin/bash
# Atomically activate a pushed frontend release — the `current` symlink flip
# alone. No env file is sourced, no migrate runs, no service is restarted;
# nginx resolves `current` per request.
# Usage: switch_release_frontend.sh <host> [release_name]
# When release_name is omitted, the newest release on the host is activated.
set -euo pipefail

host="$1"
rel_name="${2:-}"
release_root="/var/www/frontend"

if [ -z "$rel_name" ]; then
  rel_name="$(ssh "frontend@$host" "find $release_root/releases -mindepth 1 -maxdepth 1 -type d -printf '%f\n' 2>/dev/null | sort | tail -n1")"
fi
if [ -z "$rel_name" ]; then
  echo "no release given and none found under $release_root/releases on $host" >&2
  exit 1
fi

ssh "frontend@$host" bash -s <<EOF
set -e
ln -sfn $release_root/releases/$rel_name $release_root/current.tmp
mv -T $release_root/current.tmp $release_root/current
EOF
