# Incident 04: Container killed for running out of memory

## Symptom
The container exited with code 137 and wrote no application logs.

## Trigger
`scripts/incident-04.sh` starts a throwaway API container with a 30 MB memory limit.

## Checks
1. `docker inspect -f '{{.State.ExitCode}} {{.State.OOMKilled}}' <name>` returned `137 true`.
2. `docker stats` shows memory use against the limit for running containers.

## Root cause
The memory limit was too low for the application to start.

## Fix
Raise the limit (the API services use 256 MB). If usage keeps growing over time, look for a leak.

## Prevention (partly implemented)
Memory limits are set on the main services. A memory usage alert is not yet configured.
