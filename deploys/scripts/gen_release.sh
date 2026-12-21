#!/bin/bash
# Build a release tarball for an app via its Dockerfile.deb12 image.
# Usage: gen_release.sh <app_repo_dir> <local_releases_dir>
# Produces <local_releases_dir>/<timestamp>/app.tar.gz
set -euo pipefail

app_dir="$1"
releases_dir="$2"
app_name="$(basename "$app_dir")"
rel_name="$(date +"%Y%m%d_%H%M%S")"
rel_dir_path="$releases_dir/$rel_name"

mkdir -p "$rel_dir_path"

docker build -f "$app_dir/Dockerfile.deb12" -t "$app_name" "$app_dir"

docker create --name "temp-$app_name" "$app_name"
docker cp "temp-$app_name:/app" "$rel_dir_path"
docker rm "temp-$app_name"

tar -czf "$rel_dir_path/app.tar.gz" -C "$rel_dir_path" "./app"

echo "release was created: $rel_dir_path/app.tar.gz"
