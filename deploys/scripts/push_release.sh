#!/bin/bash
# Push a release tarball to an app host over the app user's SSH account.
# Usage: push_release.sh <app> <host> <local_release_dir> <release_name>
set -euo pipefail

app="$1"
host="$2"
local_dir="$3"
rel_name="$4"
remote_dir="/opt/$app/releases/$rel_name"

ssh "$app@$host" "mkdir -p $remote_dir"
scp "$local_dir/$rel_name/app.tar.gz" "$app@$host:$remote_dir/"
ssh "$app@$host" "tar -xf $remote_dir/app.tar.gz -C $remote_dir"
