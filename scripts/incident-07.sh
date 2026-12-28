#!/usr/bin/env bash
# Incident 7: a bad release must not receive traffic.
set -uo pipefail
cd "$(dirname "$0")/.."
override=$(mktemp --suffix=.yaml)
trap 'rm -f "$override"' EXIT
if grep -q api-green nginx/active.inc; then idle=api-blue; else idle=api-green; fi

cat > "$override" << YAML
services:
  $idle:
    environment:
      REDIS_URL: redis://wrong-host:6379/0
YAML

echo "== before"; cat nginx/active.inc; curl -s localhost:8080/health; echo
files=$(grep '^COMPOSE_FILE=' .env | cut -d= -f2)
if COMPOSE_FILE="$files:$override" ./scripts/deploy.sh bad-release; then
  echo "PROBLEM: bad release was accepted"
else
  echo "Deploy stopped: readiness check failed"
fi
echo "== after"; cat nginx/active.inc; curl -s localhost:8080/health; echo

echo "== restoring $idle"
docker compose up -d --no-deps --wait "$idle"
