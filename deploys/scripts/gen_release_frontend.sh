#!/bin/bash
# Build a release tarball for the frontend via its Dockerfile.deb12 image.
# Every exported VITE_* env var is forwarded as a Docker --build-arg — the
# values are baked into the bundle at build time (see frontend/Dockerfile.deb12).
# Usage: gen_release_frontend.sh <frontend_repo_dir> <local_releases_dir>
# Produces <local_releases_dir>/<timestamp>/app.tar.gz
set -euo pipefail

app_dir="$1"
releases_dir="$2"
rel_name="$(date +"%Y%m%d_%H%M%S")"
rel_dir_path="$releases_dir/$rel_name"

mkdir -p "$rel_dir_path"

build_args=()
for var in $(compgen -e); do
  case "$var" in
    VITE_*) build_args+=(--build-arg "$var=${!var}") ;;
  esac
done

docker build "${build_args[@]}" -f "$app_dir/Dockerfile.deb12" -t frontend "$app_dir"

docker create --name "temp-frontend" frontend
docker cp "temp-frontend:/app" "$rel_dir_path"
docker rm "temp-frontend"

tar -czf "$rel_dir_path/app.tar.gz" -C "$rel_dir_path" "./app"

echo "release was created: $rel_dir_path/app.tar.gz"
