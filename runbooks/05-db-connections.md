# Incident 05: Database connections exhausted

## Symptom
New clients failed with `remaining connection slots are reserved for roles with the SUPERUSER attribute`.

## Trigger
`scripts/incident-05.sh` connects 12 clients to a throwaway PostgreSQL with `max_connections=10`.

## Checks
1. Read the error in the client or application logs.
2. `SELECT usename, count(*) FROM pg_stat_activity GROUP BY 1;` showed 7 connections for `app`.

## Root cause
10 slots, 3 reserved for superusers, so only 7 were usable. 5 of 12 clients were rejected.

## Fix
Close idle or stuck sessions, and reduce client concurrency.

## Prevention
Limit the pool size in each app copy (`max_size=10` here) and keep the total of all pools
below `max_connections`. Use PgBouncer if many clients are needed.
