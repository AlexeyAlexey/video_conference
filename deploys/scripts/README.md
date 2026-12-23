# Release scripts

Release lifecycle helpers for the app slots (`backend`, `stream_server`,
`signaling_server`) and the static `frontend`. Run them from `deploys/`.
The pipeline is three decoupled steps — build a tarball locally, push it to
the host, flip the `current` symlink — so a push never activates anything
and a switch never touches the network beyond its own host.

Releases are named by timestamp (`YYYYMMDD_HHMMSS`, sortable). `push_*` and
`switch_*` take an optional release name; omit it to use the newest —
the newest timestamped dir locally for push, the newest under
`<release-root>/releases/` on the host for switch.

All remote access is SSH as `<app>@<host>` (or `frontend@<host>`) with the
deploy admin key installed by `provision.yml` — never root. The scripts can
push and activate releases but cannot change config: env files are
`root:<app>` and only the playbooks write them.

## App slots

### `gen_release.sh <app_repo_dir> <local_releases_dir>`

Builds the app's `Dockerfile.deb12` image (tagged with the repo dir's
basename), copies `/app` out of a throwaway container, and packs it into
`<local_releases_dir>/<timestamp>/app.tar.gz`. The unpacked `app/` tree is
left next to the tarball. Works for any slot whose repo ships a
`Dockerfile.deb12` producing an OTP release under `/app`.

### `push_release.sh <app> <host> <local_release_dir> [release_name]`

Copies `app.tar.gz` to `/opt/<app>/releases/<release_name>/` on the host as
`<app>@<host>` and extracts it there. Idempotent — re-pushing the same name
overwrites it.

### `switch_release.sh <app> <host> [release_name]`

Activates a pushed release on the host:

1. Atomically flips `/opt/<app>/current` (`current.tmp` + `mv -T`).
2. If the release ships an executable `bin/migrate`, sources
   `/etc/<app>/<app>.env` and runs it — `stream_server` releases have no
   database and skip this.
3. `systemctl restart <app>` — authorized by the app user's polkit rule
   (`/etc/polkit-1/rules.d/50-deploy-<app>.rules`), no sudo involved
   (`sudo systemctl` as an app user no longer works). This is also what
   starts a freshly provisioned service, since playbooks enable but
   don't start units.

Rollback: re-run with an older `release_name`.

## Frontend

Same pipeline, dedicated scripts — static content lives under
`/var/www/frontend` and there is no `<app>` arg, env file, migrate, or
service.

### `gen_release_frontend.sh <frontend_repo_dir> <local_releases_dir>`

Like `gen_release.sh` but forwards every exported `VITE_*` env var as a
Docker `--build-arg` — the values are baked into the bundle at build time,
so export them before building and rebuild when any changes (see the root
README for the full list).

### `push_release_frontend.sh <host> <local_release_dir> [release_name]`

Pushes to `/var/www/frontend/releases/<release_name>/` as
`frontend@<host>`.

### `switch_release_frontend.sh <host> [release_name]`

The atomic `current` flip alone. No env source, no migrate, no restart —
nginx resolves `/var/www/frontend/current` per request and the `frontend`
user has no polkit rule.
