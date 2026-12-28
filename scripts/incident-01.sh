#!/usr/bin/env bash
# Incident 1: stop the active API, then measure user impact and recovery.
set -euo pipefail
cd "$(dirname "$0")/.."
if grep -q api-green nginx/active.inc; then active=api-green; else active=api-blue; fi

check() { curl -s -o /dev/null -w '%{http_code}' -m 5 localhost:8080/orders || true; }

[[ $(check) == 200 ]] || { echo "Not healthy before the test"; exit 1; }
echo "$(date +%T) stopping $active"
docker compose stop "$active"
start=$SECONDS
echo "$(date +%T) user sees HTTP $(check)"
docker compose logs nginx --since 1m | grep -i error | tail -3

until [[ $(check) == 200 ]]; do
  if (( SECONDS - start > 180 )); then
    echo "No auto-recovery, starting $active by hand"
    docker compose start "$active"
    exit 1
  fi
  sleep 2
done
echo "$(date +%T) recovered after $((SECONDS - start)) seconds"
docker compose logs triage --since 5m | grep APIDown | tail -1
