#!/usr/bin/env bash
# Резервне копіювання БД sto двома способами: custom-формат (стиснений, для pg_restore) і звичайний SQL.
set -euo pipefail
cd "$(dirname "$0")/.."
stamp=$(date +%Y%m%d_%H%M)
docker compose exec -T db pg_dump -U postgres -d sto -Fc -f /backups/sto_$stamp.dump
docker compose exec -T db sh -c "pg_dump -U postgres -d sto --no-owner | gzip > /backups/sto_$stamp.sql.gz"
ls -lh backups/sto_$stamp.*
