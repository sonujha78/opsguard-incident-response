# Incident 06: Slow API because of database network latency

## Symptom
`/ready` went from about 6 ms to about 1215 ms.

## Trigger
`scripts/incident-06.sh` puts Toxiproxy between a test API and PostgreSQL and adds 300 ms latency.

## Checks
1. Measure response time before and during the problem.
2. Open a slow `slow-api` trace in Tempo to see where time is spent.

## Root cause
Network delay between the API and the database. The delay adds up across several round trips
per request (likely connection check, BEGIN, query, COMMIT).

## Fix
Removing the latency restored responses to about 5 ms.

## Prevention
Keep round trips per request low, set timeouts, and alert on p95 latency (`HighLatency`).

## Limitation
The test API is not scraped by Prometheus, so this drill does not test the `HighLatency` alert.
