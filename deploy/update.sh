#!/usr/bin/env bash
# Code-only update for Constructor Telegram Bots.
# Images are built once (or only when dependencies/Dockerfiles change);
# normal updates are: git pull -> build frontend assets -> restart app processes.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

if [[ ! -f .env ]]; then
  echo "ERROR: .env not found. Copy deploy/env.example to .env and fill in the values." >&2
  exit 1
fi

echo "==> Pulling latest code..."
git pull --ff-only
git submodule sync --recursive
git submodule update --init --recursive

mkdir -p logs sockets static media .deploy-state
touch .docker-socket-disabled

BACKEND_DEPS_HASH="$(sha256sum backend/pyproject.toml backend/uv.lock backend/Dockerfile | sha256sum | awk '{print $1}')"
NEED_BACKEND_BUILD=0
if ! docker image inspect constructor-telegram-bots-django:latest >/dev/null 2>&1; then
  NEED_BACKEND_BUILD=1
elif [[ -f .deploy-state/backend_deps.hash && "$(cat .deploy-state/backend_deps.hash)" != "$BACKEND_DEPS_HASH" ]]; then
  NEED_BACKEND_BUILD=1
fi

if [[ "$NEED_BACKEND_BUILD" == "1" ]]; then
  echo "==> Dependencies or Dockerfile changed: rebuilding backend images..."
  docker compose --profile nginx build backend django celery-worker celery-beat
fi
echo "$BACKEND_DEPS_HASH" > .deploy-state/backend_deps.hash

echo "==> Building frontend assets (existing node image, no Docker image rebuild)..."
bash deploy/build-frontend.sh

echo "==> Updating containers with the existing images..."
docker compose --profile nginx up -d --remove-orphans

echo "==> Running migrations / collectstatic with the current code..."
docker compose --profile nginx run --rm --no-deps backend

echo "==> Restarting application processes..."
docker compose --profile nginx restart django celery-worker celery-beat

echo "==> Waiting for the application to become ready..."
ready=0
for _ in $(seq 1 60); do
  if docker compose --profile nginx exec -T django python -c \
    "import os, urllib.request; host = os.environ['APP_URL'].split('://', 1)[1].split('/', 1)[0]; urllib.request.urlopen(urllib.request.Request('http://nginx/', headers={'Host': host}), timeout=5)" \
    >/dev/null 2>&1; then
    ready=1
    break
  fi
  sleep 3
done

if [[ "$ready" -ne 1 ]]; then
  echo "ERROR: application did not become ready in time." >&2
  docker compose --profile nginx ps
  docker compose --profile nginx logs --tail=50
  exit 1
fi

for service in django celery-worker celery-beat; do
  if ! docker compose --profile nginx ps --status running --services | grep -qx "$service"; then
    echo "ERROR: service '$service' is not running." >&2
    docker compose --profile nginx ps
    exit 1
  fi
done

docker compose --profile nginx ps
echo "==> Deploy finished successfully."
