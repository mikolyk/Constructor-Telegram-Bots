#!/usr/bin/env bash
# Safe update script for the Constructor Telegram Bots deployment.
# Run from the repository root: ./deploy/update.sh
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

mkdir -p logs sockets static media
touch .docker-socket-disabled

echo "==> Building and updating containers (project: constructor-telegram-bots)..."
docker compose --profile nginx up -d --build --remove-orphans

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

for service in django celery-worker celery-beat platform-bot; do
  if ! docker compose --profile nginx ps --status running --services | grep -qx "$service"; then
    echo "ERROR: service '$service' is not running." >&2
    docker compose --profile nginx ps
    exit 1
  fi
done

docker compose --profile nginx ps
echo "==> Deploy finished successfully."
