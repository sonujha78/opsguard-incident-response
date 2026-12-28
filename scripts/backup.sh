#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
umask 077
mkdir -p backups
file="backups/orders-$(date +%F-%H%M%S).sql.gz"
docker compose exec -T db pg_dump -U orders orders | gzip > "$file.tmp"
mv "$file.tmp" "$file"
find backups -name 'orders-*.sql.gz' -mtime +7 -delete
echo "Backup saved: $file"
