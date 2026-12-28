#!/usr/bin/env bash
# Incident 10: data loss and restore, inside a temporary database only.
set -euo pipefail
cd "$(dirname "$0")/.."
db=opsguard_restore_drill
pg() { docker compose exec -T db "$@"; }
count() { pg psql -U orders -d "$1" -tAc "SELECT count(*) FROM orders"; }

./scripts/backup.sh
file=$(ls -t backups/orders-*.sql.gz | head -1)

pg createdb -U orders $db
trap 'docker compose exec -T db dropdb -U orders opsguard_restore_drill' EXIT
restore() { gunzip -c "$file" | pg psql -U orders -d $db -q -v ON_ERROR_STOP=1 >/dev/null; }

restore
echo "== rows before loss: $(count $db)"
pg psql -U orders -d $db -qc "DROP TABLE orders"
echo "== table dropped"
count $db 2>&1 | head -1 || true

start=$(date +%s%N)
restore
echo "== rows after restore: $(count $db)"
echo "== restore time: $(( ($(date +%s%N) - start) / 1000000 )) ms"
echo "== rows in real database: $(count orders)"
