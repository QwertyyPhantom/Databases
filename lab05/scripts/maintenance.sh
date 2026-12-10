#!/usr/bin/env bash
# Повне обслуговування: VACUUM (поза транзакцією, утиліта vacuumdb) + процедура maintain_database().
# Запуск: bash scripts/maintenance.sh   (можна додати в cron, наприклад щонеділі о 03:00)
set -euo pipefail
cd "$(dirname "$0")/.."
docker compose exec -T db vacuumdb -U postgres -d sto --analyze-in-stages --quiet
docker compose exec -T db psql -U postgres -d sto -c "CALL maintain_database()"
