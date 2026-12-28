#!/usr/bin/env bash
# Incident 5: PostgreSQL runs out of connection slots (throwaway database).
set -uo pipefail
name=opsguard-pgtest
trap 'docker rm -f $name >/dev/null 2>&1' EXIT

docker run -d --name $name -e POSTGRES_HOST_AUTH_METHOD=trust \
  postgres:17-alpine -c max_connections=10 >/dev/null
until docker exec $name pg_isready -h 127.0.0.1 -q; do sleep 1; done
docker exec $name psql -U postgres -qc "CREATE ROLE app LOGIN"

echo "== 12 clients connect at once"
for i in {1..12}; do
  docker exec $name psql -U app -d postgres -qc "SELECT pg_sleep(15)" >/dev/null 2>/tmp/pg-$i.err &
done
sleep 5
echo "== connections by user"
docker exec $name psql -U postgres -c "SELECT usename, count(*) FROM pg_stat_activity WHERE usename IS NOT NULL GROUP BY 1"
echo "== errors"
cat /tmp/pg-*.err | sort | uniq -c
wait
rm -f /tmp/pg-*.err
