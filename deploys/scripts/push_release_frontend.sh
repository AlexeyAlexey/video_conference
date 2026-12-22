#!/bin/bash
# Push a frontend release tarball over the frontend user's SSH account.
# Static content lives under /var/www/frontend — no <app> arg needed.
# Usage: push_release_frontend.sh <host> <local_release_dir> [release_name]
# When release_name is omitted, the newest timestamped dir under
# <local_release_dir> is pushed.
set -euo pipefail

host="$1"
local_dir="$2"
rel_name="${3:-}"

if [ -z "$rel_name" ]; then
  rel_name="$(find "$local_dir" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' | sort | tail -n1)"
fi
if [ -z "$rel_name" ]; then
  echo "no release given and none found under $local_dir" >&2
  exit 1
fi
remote_dir="/var/www/frontend/releases/$rel_name"

ssh "frontend@$host" "mkdir -p $remote_dir"
scp "$local_dir/$rel_name/app.tar.gz" "frontend@$host:$remote_dir/"
ssh "frontend@$host" "tar -xf $remote_dir/app.tar.gz -C $remote_dir"
