#!/usr/bin/env bash
# Build the frontend bundle without rebuilding Docker images.
# Uses the already-pulled node:24-alpine image, a reusable node_modules
# directory and writes the result into the shared frontend_dist volume.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

ROOT="$PWD"
BUILD_DIR="$ROOT/.frontend_dist_build"
NODE_MODULES_DIR="$ROOT/.frontend_node_modules"
STATE_DIR="$ROOT/.deploy-state"
DEPS_HASH_FILE="$NODE_MODULES_DIR/.deps.hash"
SRC_HASH_FILE="$STATE_DIR/frontend.src_hash"
PROJECT_VOLUME="constructor-telegram-bots_frontend_dist"

if [[ ! -f .env ]]; then
  echo "ERROR: .env not found." >&2
  exit 1
fi

TELEGRAM_LOGIN_CLIENT_ID="$(grep -E '^TELEGRAM_LOGIN_CLIENT_ID=' .env | tail -n 1 | cut -d= -f2- || true)"
mkdir -p "$BUILD_DIR" "$NODE_MODULES_DIR" "$STATE_DIR"

DEPS_HASH="$({
  sha256sum frontend/package.json frontend/package-lock.json 2>/dev/null || true
} | sha256sum | awk '{print $1}')"
SRC_HASH="$(find frontend/src frontend/webpack.config.ts frontend/tsconfig.json frontend/package.json frontend/package-lock.json -type f -print0 2>/dev/null | sort -z | xargs -0 sha256sum | sha256sum | awk '{print $1}')"

if [[ -f "$SRC_HASH_FILE" && "$(cat "$SRC_HASH_FILE")" == "$SRC_HASH" && -n "$(ls -A "$BUILD_DIR" 2>/dev/null || true)" ]]; then
  echo "==> Frontend sources unchanged, skipping build."
  exit 0
fi

echo "==> Building frontend bundle (no image rebuild)..."
docker run --rm \
  --user "$(id -u):$(id -g)" \
  -e HOME=/tmp \
  -e npm_config_cache=/tmp/.npm \
  -e TELEGRAM_LOGIN_CLIENT_ID="$TELEGRAM_LOGIN_CLIENT_ID" \
  -v "$ROOT/frontend:/src" \
  -v "$NODE_MODULES_DIR:/src/node_modules" \
  -v "$BUILD_DIR:/src/dist" \
  -v "$DEPS_HASH_FILE:/tmp/deps.hash" \
  -w /src \
  node:24-alpine \
  sh -c '
    set -e
    CURRENT_DEPS_HASH="'"$DEPS_HASH"'"
    if [ ! -x node_modules/.bin/webpack ] || [ "$(cat /tmp/deps.hash 2>/dev/null || true)" != "$CURRENT_DEPS_HASH" ]; then
      echo "==> Installing frontend dependencies (cached in .frontend_node_modules)..."
      npm ci --omit=dev
      echo "$CURRENT_DEPS_HASH" > node_modules/.deps.hash
    fi
    npm run build
  '

# Replace the contents of the frontend_dist Docker volume with the fresh build.
docker run --rm \
  -v "$BUILD_DIR:/src:ro" \
  -v "$PROJECT_VOLUME:/dist" \
  alpine:latest \
  sh -c 'rm -rf /dist/* && cp -a /src/. /dist/'

echo "$SRC_HASH" > "$SRC_HASH_FILE"
echo "==> Frontend build finished."
