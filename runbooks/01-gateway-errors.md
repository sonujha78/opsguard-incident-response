# Incident 01: 504 Gateway Timeout when the active API is down

## Symptom
Requests to `/orders` returned HTTP 504.

## Trigger
`scripts/incident-01.sh` stops the active API container (api-green in this run).

## Checks
1. `docker compose ps -a` to find stopped containers.
2. `docker compose logs nginx` showed `upstream timed out ... while connecting to upstream`.
3. `docker compose logs triage` to see the automated action.

## Root cause
The only upstream that Nginx was sending traffic to had been stopped.

## Fix
The triage service received the `APIDown` alert and restarted the container.
If it does not: `docker compose start api-green` (or `api-blue`), or move traffic with `scripts/deploy.sh`.

## Result
Service recovered 43 seconds after the container was stopped.

## Prevention (not yet implemented)
- Let Nginx fail over to the other colour automatically.
- Shorten the alert delay, while watching for false alarms.

## Note
The triage service restarts a given container at most once in 5 minutes.
