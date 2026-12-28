#!/usr/bin/env bash
# Incident 6: network latency between the API and the database.
set -euo pipefail
cd "$(dirname "$0")/.."
source <(grep '^POSTGRES_PASSWORD=' .env)
net=opsguard-incident-response_default
trap 'docker rm -f toxi slowapi >/dev/null 2>&1' EXIT

docker run -d --name toxi --network $net ghcr.io/shopify/toxiproxy:2.12.0 >/dev/null
sleep 3
docker exec toxi /toxiproxy-cli create -l 0.0.0.0:5433 -u db:5432 pg >/dev/null
docker create --name slowapi --network $net \
  -e DATABASE_URL=postgresql://orders:$POSTGRES_PASSWORD@toxi:5433/orders \
  -e REDIS_URL=redis://cache:6379/0 \
  -e OTEL_EXPORTER_OTLP_ENDPOINT=http://tempo:4318 -e OTEL_SERVICE_NAME=slow-api \
  opsguard-api:blue >/dev/null
docker network connect opsguard-monitoring slowapi
docker start slowapi >/dev/null
sleep 10

measure() {
  docker exec slowapi python -c "
import time, urllib.request
for _ in range(5):
    t = time.time(); urllib.request.urlopen('http://localhost:8000/ready', timeout=10)
    print(f'{(time.time() - t) * 1000:.0f} ms', end='  ')
print()"
}
echo "== before"; measure
docker exec toxi /toxiproxy-cli toxic add -t latency -a latency=300 pg >/dev/null
echo "== with 300 ms latency"; measure
docker exec toxi /toxiproxy-cli toxic remove -n latency_downstream pg >/dev/null
echo "== after removing it"; measure
sleep 10
