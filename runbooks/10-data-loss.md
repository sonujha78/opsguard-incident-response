# Incident 10: Data loss and restore

## Symptom
Queries failed with `relation "orders" does not exist`.

## Trigger
`scripts/incident-10.sh` restores a backup into a temporary database and drops the table there.

## Checks
1. Confirm which database and table are affected.
2. Find the latest backup in `backups/`.

## Root cause
The table was dropped (deliberately, in the temporary database).

## Fix
Restore the latest `pg_dump` backup. The row count went back to 1, in about 0.45 s.

## Prevention
Daily backup by cron (`ansible/playbook.yml`), kept for 7 days. Test restores regularly.

## Limitation
The data set was one row, so the time says nothing about large databases.
Backups stay on the same machine; a real system needs an off-host copy.
