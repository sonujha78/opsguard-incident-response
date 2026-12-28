#!/usr/bin/env bash
# Incident 3: a container crash-loops because of a bad environment value.
set -uo pipefail
cd "$(dirname "$0")/.."
name=opsguard-crashloop
trap 'docker rm -f $name >/dev/null 2>&1' EXIT

docker run -d --name $name --restart on-failure:5 \
  -e DATABASE_URL=postgresql://x:x@db/x -e REDIS_URL=wrong-value \
  opsguard-api:blue >/dev/null
sleep 20
echo "== state"
docker inspect -f 'status={{.State.Status}} exit={{.State.ExitCode}} restarts={{.RestartCount}}' $name
echo "== logs"
docker logs $name 2>&1 | grep -iE "error|exception" | tail -3
