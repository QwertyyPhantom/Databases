#!/usr/bin/env bash
# Ручна резервна копія з комп'ютера (потрібен лише Docker):  bash scripts/backup.sh
set -euo pipefail
cd "$(dirname "$0")/.."
f="sto_$(date +%Y%m%d_%H%M%S).dump"
docker compose exec -T db pg_dump -U postgres -d sto -Fc > "backups/$f"
echo "Створено backups/$f ($(du -h "backups/$f" | cut -f1))"
