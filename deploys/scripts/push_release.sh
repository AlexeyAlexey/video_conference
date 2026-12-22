#!/bin/bash
# Push a release tarball to an app host over the app user's SSH account.
# Usage: push_release.sh <app> <host> <local_release_dir> [release_name]
# When release_name is omitted, the newest timestamped dir under
# <local_release_dir> is pushed.
set -euo pipefail

app="$1"
host="$2"
local_dir="$3"
rel_name="${4:-}"

if [ -z "$rel_name" ]; then
  rel_name="$(find "$local_dir" -mindepth 1 -maxdepth 1 -type d -printf '%f\n' | sort | tail -n1)"
fi
if [ -z "$rel_name" ]; then
  echo "no release given and none found under $local_dir" >&2
  exit 1
fi
remote_dir="/opt/$app/releases/$rel_name"

ssh "$app@$host" "mkdir -p $remote_dir"
scp "$local_dir/$rel_name/app.tar.gz" "$app@$host:$remote_dir/"
ssh "$app@$host" "tar -xf $remote_dir/app.tar.gz -C $remote_dir"
