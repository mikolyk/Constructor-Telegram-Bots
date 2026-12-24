#!/usr/bin/env bash
# Issue (or keep) a Let's Encrypt certificate for the given domain using the
# existing Cloudflare DNS-01 credentials on the vfxalert production server.
# Usage: ./deploy/issue-cert.sh [domain]
set -euo pipefail

DOMAIN="${1:-tg-bots.vfxalert.com}"
CERTBOT_DIR="/www/certbot"

if [[ ! -f "$CERTBOT_DIR/credentials.ini" ]]; then
  echo "ERROR: $CERTBOT_DIR/credentials.ini not found." >&2
  exit 1
fi

docker run --rm \
  -v "$CERTBOT_DIR/letsencrypt/etc:/etc/letsencrypt" \
  -v "$CERTBOT_DIR/letsencrypt/var:/var/lib/letsencrypt" \
  -v "$CERTBOT_DIR/credentials.ini:/credentials.ini:ro" \
  certbot/dns-cloudflare certonly \
    --agree-tos --no-eff-email \
    --dns-cloudflare --dns-cloudflare-credentials /credentials.ini \
    -m am@vfxalert.com \
    -d "$DOMAIN"
