# Incident 03: Container keeps restarting

## Symptom
The container restarted 5 times and then stayed `exited` with exit code 1.

## Trigger
`scripts/incident-03.sh` starts a throwaway API container with `REDIS_URL=wrong-value`.

## Checks
1. `docker ps -a` to see the status.
2. `docker inspect -f '{{.State.ExitCode}} {{.RestartCount}}' <name>`.
3. `docker logs <name>` showed `ValueError: Redis URL must specify one of the following schemes`.

## Root cause
Invalid environment value. The app failed while starting, so every restart failed the same way.

## Fix
Set a valid value (`redis://cache:6379/0`) and recreate the container.

## Prevention
Deploy with `scripts/deploy.sh`: traffic moves only after the new container is healthy and ready.
