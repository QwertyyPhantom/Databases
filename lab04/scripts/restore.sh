#!/usr/bin/env bash
# Відновлення бази з копії:  bash scripts/restore.sh backups/sto_YYYYMMDD_HHMMSS.dump
# Відновлює в окрему базу sto_restore (поточна база не змінюється) і порівнює кількість записів.
set -euo pipefail
cd "$(dirname "$0")/.."
[ -f "${1:-}" ] || { echo "Вкажіть файл копії: bash scripts/restore.sh backups/<файл>.dump"; exit 1; }
docker compose exec -T db psql -U postgres -qc "DROP DATABASE IF EXISTS sto_restore" -c "CREATE DATABASE sto_restore"
docker compose exec -T db pg_restore -U postgres -d sto_restore --no-owner < "$1"
for db in sto sto_restore; do
  echo "== $db"
  docker compose exec -T db psql -U postgres -d "$db" -tAc \
    "SELECT string_agg(t || '=' || n, '  ') FROM (SELECT 'clients' t, COUNT(*) n FROM clients UNION ALL SELECT 'cars', COUNT(*) FROM cars
     UNION ALL SELECT 'orders', COUNT(*) FROM repair_orders UNION ALL SELECT 'payments', COUNT(*) FROM payments
     UNION ALL SELECT 'audit_log', COUNT(*) FROM audit_log) x"
done
echo "Щоб замінити робочу базу копією: docker compose exec db pg_restore -U postgres -d sto --clean --if-exists < $1"
