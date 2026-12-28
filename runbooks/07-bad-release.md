# Incident 07: Bad release blocked before receiving traffic

## Symptom
The new container was healthy, but `/ready` returned HTTP 503.

## Trigger
`scripts/incident-07.sh` deploys to the idle colour with a wrong Redis host.

## Checks
1. Output of `scripts/deploy.sh`.
2. `cat nginx/active.inc` to confirm which colour serves traffic.

## Root cause
Wrong Redis host. `/health` only shows that the process is up; `/ready` also checks dependencies.

## Fix
No user-facing fix was needed. The idle container was recreated with the correct settings.

## Prevention
The deploy script switches traffic only after the readiness check passes.
