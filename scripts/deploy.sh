#!/usr/bin/env bash
# Usage: scripts/deploy.sh <version>
set -euo pipefail
cd "$(dirname "$0")/.."
version="${1:?usage: deploy.sh <version>}"

if grep -q api-blue nginx/active.inc; then idle=green; else idle=blue; fi
echo "Deploying $version to $idle"

export "${idle^^}_VERSION=$version"
docker compose up -d --build --no-deps --wait "api-$idle"
docker compose exec -T "api-$idle" python -c \
  "import urllib.request; urllib.request.urlopen('http://localhost:8000/ready', timeout=5)"

cp nginx/active.inc /tmp/active.inc.bak
echo "set \$backend api-$idle;" > nginx/active.inc
if ! docker compose exec -T nginx nginx -t; then
  cp /tmp/active.inc.bak nginx/active.inc
  exit 1
fi
docker compose exec -T nginx nginx -s reload
echo "Traffic is now on $idle ($version)"
