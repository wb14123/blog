#!/usr/bin/env bash
set -euo pipefail

# Starts the development container for /home/wangbin/blog and opens a shell.
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
IMAGE=blog-dev:latest
CONTAINER=blog-dev
STORE=blog-dev-store

podman image exists "$IMAGE" || {
  echo "Image $IMAGE is missing. Run $PROJECT_DIR/build-dev-container.sh first." >&2
  exit 1
}

# Remove only stopped leftovers of this name. A running container is never forced.
if podman container exists "$CONTAINER"; then
  if [ "$(podman inspect --format '{{.State.Running}}' "$CONTAINER")" = true ]; then
    echo "Container $CONTAINER is already running. Stop it first." >&2
    exit 1
  fi
  podman rm "$CONTAINER" >/dev/null
fi

# Reuse the store volume when it is already there. podman volume create fails on
# an existing name.
podman volume exists "$STORE" || podman volume create "$STORE" >/dev/null

MOUNTS=(
  --volume "$PROJECT_DIR:$PROJECT_DIR"
  --volume "$STORE:/blog-dev/store"
  --volume /home/wangbin/.gitconfig:/home/wangbin/.gitconfig:ro
  --volume /home/wangbin/.global_ignore:/home/wangbin/.global_ignore:ro
)

cat <<'USAGE'
Dev container blog-dev, image blog-dev:latest, engine podman.
Project root /home/wangbin/blog is mounted read-write, so container commands
change host files. Builds and outputs (jekyll/_site, .jekyll-cache, add-book/target)
stay in the checkout and are visible to host tools.
Dependency store volume blog-dev-store holds gem installs plus sbt and coursier
caches. It is kept between runs and survives image rebuilds.
The first run, and any run after jekyll/Gemfile.lock changes, needs one manual
install from inside this shell:
  cd jekyll && bundle install
Reset the store with: podman volume rm blog-dev-store
Commands, run from /home/wangbin/blog inside this shell:
  cd jekyll && bundle exec jekyll build
  cd jekyll && bundle exec jekyll serve --watch --host 0.0.0.0   then http://127.0.0.1:4001
  ./add-book/add-book.sh <goodreads-url> jekyll/_books
  ./newpost.sh "<title>"
Exit this shell with exit or Ctrl-D. The container is removed; volume
blog-dev-store is kept for the next run.
Keep the foreground shell open. From another host terminal at /home/wangbin/blog run:
  tcode -c blog-dev --container-runtime podman
Optional default configuration for every host tcode session, only if you want it:
  run tcode project-config-path on the host from /home/wangbin/blog. It prints a
  directory, not a file path. Edit config.toml in that directory; create the
  directory and the file if they are missing, and keep existing keys and sections.
  Put these two lines at the top, before any section header:
    container = "blog-dev"
    container_runtime = "podman"
  Then start a fresh plain host tcode session from the same root while this
  container runs. This script does not change that configuration.
USAGE

exec podman run --rm --interactive --tty \
  --name "$CONTAINER" \
  "${MOUNTS[@]}" \
  --env HOME=/home/wangbin \
  --publish 4001:4001 \
  --workdir "$PROJECT_DIR" \
  "$IMAGE" bash
