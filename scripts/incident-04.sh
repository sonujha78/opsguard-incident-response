#!/usr/bin/env bash
# Incident 4: the API is killed because its memory limit is too low.
set -uo pipefail
name=opsguard-oom
trap 'docker rm -f $name >/dev/null 2>&1' EXIT

docker run -d --name $name --memory 30m --memory-swap 30m \
  -e DATABASE_URL=postgresql://x:x@db/x -e REDIS_URL=redis://cache:6379/0 \
  opsguard-api:blue >/dev/null
sleep 20
echo "== state"
docker inspect -f 'status={{.State.Status}} exit={{.State.ExitCode}} oomkilled={{.State.OOMKilled}}' $name
echo "== logs"
docker logs $name 2>&1 | tail -3
