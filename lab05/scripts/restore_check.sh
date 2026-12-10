#!/usr/bin/env bash
# Відновлення копії в нову базу sto_restore і порівняння кількості рядків з робочою базою.
# Запуск: bash scripts/restore_check.sh backups/sto_YYYYMMDD_HHMM.dump
set -euo pipefail
cd "$(dirname "$0")/.."
file=$(basename "${1:?Вкажіть файл копії}")
docker compose exec -T db dropdb -U postgres --if-exists sto_restore
docker compose exec -T db createdb -U postgres sto_restore
docker compose exec -T db pg_restore -U postgres -d sto_restore --no-owner --jobs 2 "/backups/$file"
q="SELECT 'clients' t, COUNT(*) FROM clients UNION ALL SELECT 'cars', COUNT(*) FROM cars
   UNION ALL SELECT 'repair_orders', COUNT(*) FROM repair_orders UNION ALL SELECT 'payments', COUNT(*) FROM payments
   UNION ALL SELECT 'audit_log', COUNT(*) FROM audit_log"
for db in sto sto_restore; do
  echo "== $db"; docker compose exec -T db psql -U postgres -d $db -tAF ' = ' -c "$q"
done
